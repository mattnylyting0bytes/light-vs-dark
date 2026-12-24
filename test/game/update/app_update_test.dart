import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lightvsdark/game/update/app_update_models.dart';

void main() {
  group('SemanticVersion', () {
    test('parses valid versions and compares accurately', () {
      final SemanticVersion? v1 = SemanticVersion.tryParse('1.0.0');
      final SemanticVersion? v2 = SemanticVersion.tryParse('v1.0.1');
      final SemanticVersion? v3 = SemanticVersion.tryParse(' 2.3.10+5 ');
      final SemanticVersion? v109 = SemanticVersion.tryParse('1.0.9');
      final SemanticVersion? v110 = SemanticVersion.tryParse('1.1.0');

      expect(v1, isNotNull);
      expect(v2, isNotNull);
      expect(v3, isNotNull);
      expect(v1!.toString(), '1.0.0');
      expect(v2!.toString(), '1.0.1');
      expect(v3!.toString(), '2.3.10');

      expect(v1.compareTo(v2), lessThan(0));
      expect(v2.compareTo(v1), greaterThan(0));
      expect(v2.compareTo(SemanticVersion.tryParse('1.0.1')!), 0);
      expect(v109!.compareTo(v110!), lessThan(0));
      expect(v110.compareTo(v3), lessThan(0));
    });

    test('rejects invalid version strings', () {
      expect(SemanticVersion.tryParse(null), isNull);
      expect(SemanticVersion.tryParse(''), isNull);
      expect(SemanticVersion.tryParse('v1.0'), isNull);
      expect(SemanticVersion.tryParse('1.0.a'), isNull);
      expect(SemanticVersion.tryParse('-1.0.0'), isNull);
      expect(SemanticVersion.tryParse('1.0.0.0'), isNull);
    });
  });

  group('isTrustedGithubApkUrl & parseLatestReleaseJson', () {
    test('parses valid GitHub release JSON with trusted APK asset URL', () {
      final Map<String, Object?> json = <String, Object?>{
        'tag_name': 'v1.0.2',
        'body': 'Bug fixes and worker retreat',
        'assets': <Map<String, Object?>>[
          <String, Object?>{
            'name': 'notes.txt',
            'browser_download_url': 'https://github.com/mattnylyting0bytes/light-vs-dark/releases/download/v1.0.2/notes.txt',
            'size': 120,
          },
          <String, Object?>{
            'name': 'app-release.apk',
            'browser_download_url': 'https://github.com/mattnylyting0bytes/light-vs-dark/releases/download/v1.0.2/app-release.apk',
            'size': 51200000,
          },
        ],
      };

      final ReleaseUpdateInfo? info = parseLatestReleaseJson(json);
      expect(info, isNotNull);
      expect(info!.version.toString(), '1.0.2');
      expect(info.tagName, 'v1.0.2');
      expect(info.apkName, 'app-release.apk');
      expect(info.apkSizeBytes, 51200000);
      expect(info.releaseNotes, 'Bug fixes and worker retreat');
    });

    test('allows objects.githubusercontent.com HTTPS asset URLs', () {
      expect(
        isTrustedGithubApkUrl(
          'https://objects.githubusercontent.com/github-production-release-asset/app.apk',
        ),
        isTrue,
      );
      expect(isTrustedGithubApkUrl('http://github.com/a/b/app.apk'), isFalse);
      expect(isTrustedGithubApkUrl('https://evil.example.com/app.apk'), isFalse);
      expect(isTrustedGithubApkUrl('https://github.com.evil.com/app.apk'), isFalse);
      expect(isTrustedGithubApkUrl(''), isFalse);
    });

    test('rejects malformed, untrusted, missing-APK, or oversized releases', () {
      expect(parseLatestReleaseJson(null), isNull);
      expect(parseLatestReleaseJson('not a map'), isNull);

      // Invalid tag.
      expect(
        parseLatestReleaseJson(<String, Object?>{
          'tag_name': 'beta',
          'assets': <Map<String, Object?>>[
            <String, Object?>{
              'name': 'app.apk',
              'browser_download_url': 'https://github.com/a/b/app.apk',
              'size': 10000,
            },
          ],
        }),
        isNull,
      );

      // Untrusted host.
      expect(
        parseLatestReleaseJson(<String, Object?>{
          'tag_name': 'v1.0.2',
          'assets': <Map<String, Object?>>[
            <String, Object?>{
              'name': 'app.apk',
              'browser_download_url': 'https://evil.example.com/app.apk',
              'size': 10000,
            },
          ],
        }),
        isNull,
      );

      // Oversized APK (> 120 MB).
      expect(
        parseLatestReleaseJson(<String, Object?>{
          'tag_name': 'v1.0.2',
          'assets': <Map<String, Object?>>[
            <String, Object?>{
              'name': 'app.apk',
              'browser_download_url': 'https://github.com/a/b/app.apk',
              'size': AppUpdateConfig.maxApkBytes + 1,
            },
          ],
        }),
        isNull,
      );

      // No APK asset.
      expect(
        parseLatestReleaseJson(<String, Object?>{
          'tag_name': 'v1.0.2',
          'assets': <Map<String, Object?>>[
            <String, Object?>{
              'name': 'readme.md',
              'browser_download_url': 'https://github.com/a/b/readme.md',
              'size': 500,
            },
          ],
        }),
        isNull,
      );
    });
  });

  group('isValidApkHeader & evaluateReleaseUpdate', () {
    test('checks ZIP/APK magic bytes PK\\x03\\x04', () {
      expect(isValidApkHeader(Uint8List.fromList(<int>[0x50, 0x4B, 0x03, 0x04, 0x00])), isTrue);
      expect(isValidApkHeader(Uint8List(0)), isFalse);
      expect(isValidApkHeader(Uint8List.fromList(<int>[0x50, 0x4B])), isFalse);
      expect(isValidApkHeader(Uint8List.fromList('<!DO'.codeUnits)), isFalse);
    });

    test('evaluates updateAvailable vs upToDate accurately', () {
      final ReleaseUpdateInfo v102 = ReleaseUpdateInfo(
        version: SemanticVersion.tryParse('1.0.2')!,
        tagName: 'v1.0.2',
        apkUrl: 'https://github.com/a/b/app.apk',
        apkName: 'app.apk',
        apkSizeBytes: 50000000,
        releaseNotes: '',
      );
      final ReleaseUpdateInfo v101 = ReleaseUpdateInfo(
        version: SemanticVersion.tryParse('1.0.1')!,
        tagName: 'v1.0.1',
        apkUrl: 'https://github.com/a/b/app.apk',
        apkName: 'app.apk',
        apkSizeBytes: 50000000,
        releaseNotes: '',
      );
      final ReleaseUpdateInfo v100 = ReleaseUpdateInfo(
        version: SemanticVersion.tryParse('1.0.0')!,
        tagName: 'v1.0.0',
        apkUrl: 'https://github.com/a/b/app.apk',
        apkName: 'app.apk',
        apkSizeBytes: 50000000,
        releaseNotes: '',
      );

      final UpdateCheckResult avail = evaluateReleaseUpdate(
        currentVersion: '1.0.1',
        latest: v102,
      );
      expect(avail.status, UpdateCheckStatus.updateAvailable);
      expect(avail.update?.version.toString(), '1.0.2');

      expect(
        evaluateReleaseUpdate(currentVersion: '1.0.1', latest: v101).status,
        UpdateCheckStatus.upToDate,
      );
      expect(
        evaluateReleaseUpdate(currentVersion: '1.0.1', latest: v100).status,
        UpdateCheckStatus.upToDate,
      );
      expect(
        evaluateReleaseUpdate(currentVersion: '1.0.1', latest: null).status,
        UpdateCheckStatus.upToDate,
      );
    });
  });
}
