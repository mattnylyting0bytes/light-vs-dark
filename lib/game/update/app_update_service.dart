import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'app_update_models.dart';

/// User-facing exception thrown when downloading or launching an update APK fails.
class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Outcome returned after downloading an APK and invoking the Android installer.
enum InstallLaunchResult { launched, permissionRequired }

/// Interface for checking, downloading, and installing app updates.
abstract interface class AppUpdateService {
  Future<String> getCurrentVersion();
  Future<UpdateCheckResult> checkForUpdate();
  Future<InstallLaunchResult> downloadAndInstall(
    ReleaseUpdateInfo release, {
    required void Function(double progress) onProgress,
  });
}

/// Safe no-op updater used in headless widget tests.
class NoopAppUpdateService implements AppUpdateService {
  @override
  Future<String> getCurrentVersion() async => AppUpdateConfig.fallbackAppVersion;

  @override
  Future<UpdateCheckResult> checkForUpdate() async => const UpdateCheckResult(
        status: UpdateCheckStatus.upToDate,
        currentVersion: AppUpdateConfig.fallbackAppVersion,
      );

  @override
  Future<InstallLaunchResult> downloadAndInstall(
    ReleaseUpdateInfo release, {
    required void Function(double progress) onProgress,
  }) async {
    onProgress(1.0);
    return InstallLaunchResult.launched;
  }
}

/// Checks GitHub Releases, downloads the APK safely, and invokes the native Android installer.
class GitHubAppUpdateService implements AppUpdateService {
  static const MethodChannel _channel = MethodChannel('com.example.lightvsdark/updater');
  static const Duration _timeout = Duration(seconds: 15);
  static const int _minValidApkBytes = 1024;

  @override
  Future<String> getCurrentVersion() async {
    try {
      final String? version = await _channel.invokeMethod<String>('getAppVersion');
      if (version != null && version.trim().isNotEmpty) {
        return version.trim();
      }
    } catch (_) {
      // Fallback for non-Android dev targets.
    }
    return AppUpdateConfig.fallbackAppVersion;
  }

  @override
  Future<UpdateCheckResult> checkForUpdate() async {
    final String currentVersion = await getCurrentVersion();
    final HttpClient client = HttpClient()..connectionTimeout = _timeout;
    try {
      final HttpClientRequest request =
          await client.getUrl(Uri.parse(AppUpdateConfig.latestReleaseApiUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'LightVsDark-Android');
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');

      final HttpClientResponse response = await request.close().timeout(_timeout);
      if (response.statusCode == HttpStatus.notFound) {
        // No releases published yet on GitHub.
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          currentVersion: currentVersion,
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.error,
          currentVersion: currentVersion,
          errorMessage: 'Update check failed (HTTP ${response.statusCode}).',
        );
      }

      final String body = await response.transform(utf8.decoder).join();
      final Object? decoded = jsonDecode(body);
      final ReleaseUpdateInfo? latest = parseLatestReleaseJson(decoded);
      return evaluateReleaseUpdate(currentVersion: currentVersion, latest: latest);
    } catch (error) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.error,
        currentVersion: currentVersion,
        errorMessage: 'Could not check for updates: $error',
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<InstallLaunchResult> downloadAndInstall(
    ReleaseUpdateInfo release, {
    required void Function(double progress) onProgress,
  }) async {
    if (!isTrustedGithubApkUrl(release.apkUrl)) {
      throw const AppUpdateException('Update download URL is not trusted.');
    }

    final String? cacheDir = await _channel.invokeMethod<String>('getUpdateCacheDir');
    if (cacheDir == null || cacheDir.isEmpty) {
      throw const AppUpdateException('Could not access update cache folder.');
    }

    final String safeVersion = release.version.toString();
    final File finalFile = File('$cacheDir${Platform.pathSeparator}light-vs-dark-$safeVersion.apk');
    final File partFile = File('${finalFile.path}.part');

    final HttpClient client = HttpClient()..connectionTimeout = _timeout;
    IOSink? sink;
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(release.apkUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'LightVsDark-Android');
      request.followRedirects = true;

      final HttpClientResponse response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw AppUpdateException('Download failed (HTTP ${response.statusCode}).');
      }
      if (response.redirects.isNotEmpty) {
        final Uri finalRedirect = response.redirects.last.location;
        if (!isTrustedGithubApkUrl(finalRedirect.toString())) {
          throw const AppUpdateException('Redirected to an untrusted URL.');
        }
      }

      final int expectedTotal =
          release.apkSizeBytes > 0 ? release.apkSizeBytes : response.contentLength;
      if (expectedTotal > AppUpdateConfig.maxApkBytes) {
        throw const AppUpdateException('Update file is unexpectedly large.');
      }

      if (await partFile.exists()) {
        await partFile.delete();
      }
      sink = partFile.openWrite();

      int receivedBytes = 0;
      final List<int> headerBytes = <int>[];
      await for (final List<int> chunk in response) {
        receivedBytes += chunk.length;
        if (receivedBytes > AppUpdateConfig.maxApkBytes) {
          throw const AppUpdateException('Update file exceeded maximum allowed size.');
        }
        if (headerBytes.length < 4) {
          final int needed = 4 - headerBytes.length;
          headerBytes.addAll(chunk.take(needed));
        }
        sink.add(chunk);
        if (expectedTotal > 0) {
          onProgress((receivedBytes / expectedTotal).clamp(0.0, 1.0));
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (receivedBytes < _minValidApkBytes || !isValidApkHeader(Uint8List.fromList(headerBytes))) {
        throw const AppUpdateException('Downloaded file is not a valid Android APK.');
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalFile.path);
      onProgress(1.0);

      final String? launchStatus = await _channel.invokeMethod<String>(
        'installApk',
        <String, Object?>{'filePath': finalFile.path},
      );
      if (launchStatus == 'permission_required') {
        return InstallLaunchResult.permissionRequired;
      }
      return InstallLaunchResult.launched;
    } on AppUpdateException {
      await _cleanupPart(sink, partFile);
      rethrow;
    } catch (error) {
      await _cleanupPart(sink, partFile);
      throw AppUpdateException('Update failed: $error');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _cleanupPart(IOSink? sink, File partFile) async {
    try {
      await sink?.close();
    } catch (_) {
      // Ignore secondary sink close errors during cleanup.
    }
    try {
      if (await partFile.exists()) {
        await partFile.delete();
      }
    } catch (_) {
      // Ignore cleanup deletion errors.
    }
  }
}
