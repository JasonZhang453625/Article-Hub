import 'package:flutter_test/flutter_test.dart';

import '../tools/release.dart' as driver;
import '../tools/verify_release.dart' as verifier;

void main() {
  test('explicit versions are canonical and map to the Android build code', () {
    expect(driver.requestedVersion(['--version=2.6.0'])?.versionCode, 20600);
    expect(driver.requestedVersion([]), isNull);
    for (final arg in ['--version', '--version=2.06.0', '--version=v2.6.0']) {
      expect(() => driver.requestedVersion([arg]), throwsFormatException);
    }
  });

  test('release scope excludes local tooling, scratch files and gitlinks', () {
    for (final path in [
      'pubspec.lock',
      'scratchpad/x',
      'landing-page',
      '.commandcode/a',
    ]) {
      expect(driver.isUnrelatedPath(path), isTrue);
    }
    expect(driver.isUnrelatedPath('lib/中文 文件.dart'), isFalse);
  });

  test(
    'release verification requires real uploaded assets and matching bytes',
    () {
      final sha = 'a' * 64;
      final manifest = {'version': '2.6.0', 'size': 1234, 'sha256': sha};
      final apk = <String, dynamic>{
        'name': 'app-release.apk',
        'state': 'uploaded',
        'size': 1234,
        'digest': 'sha256:$sha',
      };
      final assets = [
        apk,
        {'name': 'app-release.apk.sha256', 'state': 'uploaded'},
        {'name': 'latest.json', 'state': 'uploaded'},
      ];
      final release = {
        'tag_name': 'v2.6.0',
        'draft': false,
        'prerelease': false,
        'assets': assets,
      };
      bool valid() => verifier.matchesRelease(release, manifest, '2.6.0');
      expect(valid(), isTrue);
      for (final entry in {
        'size': 1,
        'digest': 'sha256:wrong',
        'state': 'new',
      }.entries) {
        final original = apk[entry.key];
        apk[entry.key] = entry.value;
        expect(valid(), isFalse);
        apk[entry.key] = original;
      }
      release['draft'] = true;
      expect(valid(), isFalse);
      release['draft'] = false;
      assets.removeLast();
      expect(valid(), isFalse);
    },
  );
}
