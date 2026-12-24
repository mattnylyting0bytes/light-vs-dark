import 'dart:typed_data';

/// Configuration constants for the GitHub Releases in-app updater.
abstract final class AppUpdateConfig {
  static const String fallbackAppVersion = '1.0.1';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/mattnylyting0bytes/light-vs-dark/releases/latest';
  static const int maxApkBytes = 120 * 1024 * 1024; // 120 MB safety cap
}

/// Strict `MAJOR.MINOR.PATCH` semantic version representation.
class SemanticVersion implements Comparable<SemanticVersion> {
  const SemanticVersion({
    required this.major,
    required this.minor,
    required this.patch,
  });

  final int major;
  final int minor;
  final int patch;

  static final RegExp _pattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$');

  static SemanticVersion? tryParse(String? raw) {
    if (raw == null) {
      return null;
    }
    final Match? match = _pattern.firstMatch(raw.trim());
    if (match == null) {
      return null;
    }
    final int? major = int.tryParse(match.group(1)!);
    final int? minor = int.tryParse(match.group(2)!);
    final int? patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) {
      return null;
    }
    return SemanticVersion(major: major, minor: minor, patch: patch);
  }

  @override
  int compareTo(SemanticVersion other) {
    if (major != other.major) {
      return major.compareTo(other.major);
    }
    if (minor != other.minor) {
      return minor.compareTo(other.minor);
    }
    return patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
}

/// Validated metadata for an APK asset published on GitHub Releases.
class ReleaseUpdateInfo {
  const ReleaseUpdateInfo({
    required this.version,
    required this.tagName,
    required this.apkUrl,
    required this.apkName,
    required this.apkSizeBytes,
    required this.releaseNotes,
  });

  final SemanticVersion version;
  final String tagName;
  final String apkUrl;
  final String apkName;
  final int apkSizeBytes;
  final String releaseNotes;
}

/// Result status returned by an update check.
enum UpdateCheckStatus { upToDate, updateAvailable, error }

/// Immutable result of checking GitHub Releases for a newer version.
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    required this.currentVersion,
    this.update,
    this.errorMessage,
  });

  final UpdateCheckStatus status;
  final String currentVersion;
  final ReleaseUpdateInfo? update;
  final String? errorMessage;
}

/// Allows only HTTPS downloads hosted on GitHub release domains.
bool isTrustedGithubApkUrl(String rawUrl) {
  final Uri? uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    return false;
  }
  final String host = uri.host.toLowerCase();
  return host == 'github.com' || host.endsWith('.githubusercontent.com');
}

/// Parses and validates a GitHub Releases `/releases/latest` JSON payload.
ReleaseUpdateInfo? parseLatestReleaseJson(Object? rawJson) {
  if (rawJson is! Map<Object?, Object?>) {
    return null;
  }
  final Object? tagRaw = rawJson['tag_name'];
  final Object? assetsRaw = rawJson['assets'];
  if (tagRaw is! String || assetsRaw is! List<Object?>) {
    return null;
  }

  final SemanticVersion? version = SemanticVersion.tryParse(tagRaw);
  if (version == null) {
    return null;
  }

  final Object? bodyRaw = rawJson['body'];
  final String notes = bodyRaw is String ? bodyRaw.trim() : '';

  for (int i = 0; i < assetsRaw.length; i++) {
    final Object? item = assetsRaw[i];
    if (item is! Map<Object?, Object?>) {
      continue;
    }
    final Object? nameRaw = item['name'];
    final Object? urlRaw = item['browser_download_url'];
    final Object? sizeRaw = item['size'];
    if (nameRaw is! String || urlRaw is! String || sizeRaw is! int) {
      continue;
    }
    if (!nameRaw.toLowerCase().endsWith('.apk')) {
      continue;
    }
    if (!isTrustedGithubApkUrl(urlRaw)) {
      continue;
    }
    if (sizeRaw <= 0 || sizeRaw > AppUpdateConfig.maxApkBytes) {
      continue;
    }

    return ReleaseUpdateInfo(
      version: version,
      tagName: tagRaw.trim(),
      apkUrl: urlRaw.trim(),
      apkName: nameRaw.trim(),
      apkSizeBytes: sizeRaw,
      releaseNotes: notes,
    );
  }
  return null;
}

/// Verifies that the downloaded file starts with the ZIP/APK header (`PK\x03\x04`).
bool isValidApkHeader(Uint8List bytes) {
  return bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;
}

/// Compares the running app version against a parsed latest release.
UpdateCheckResult evaluateReleaseUpdate({
  required String currentVersion,
  required ReleaseUpdateInfo? latest,
}) {
  if (latest == null) {
    return UpdateCheckResult(
      status: UpdateCheckStatus.upToDate,
      currentVersion: currentVersion,
    );
  }
  final SemanticVersion? current = SemanticVersion.tryParse(currentVersion);
  if (current == null || latest.version.compareTo(current) > 0) {
    return UpdateCheckResult(
      status: UpdateCheckStatus.updateAvailable,
      currentVersion: currentVersion,
      update: latest,
    );
  }
  return UpdateCheckResult(
    status: UpdateCheckStatus.upToDate,
    currentVersion: currentVersion,
  );
}
