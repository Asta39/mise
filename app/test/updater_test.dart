import 'package:flutter_test/flutter_test.dart';
import 'package:mise/data/updater.dart';

void main() {
  test('versions compare by number, not text', () {
    expect(compareVersions('1.1.0', '1.0.0'), 1);
    expect(compareVersions('v1.10.0', '1.9.2'), 1);
    expect(compareVersions('1.0.0', '1.0.0+2'), 0);
    expect(compareVersions('1.0', '1.0.1'), -1);
    expect(compareVersions('v2.0.0', 'v1.99.99'), 1);
  });

  test('install errors read as plain words', () {
    expect(friendlyInstallError('INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package signatures do not match'), contains('installed a different way'));
    expect(friendlyInstallError('INSTALL_FAILED_VERSION_DOWNGRADE: Downgrade detected'), contains('newer build'));
    expect(friendlyInstallError(''), contains('cancelled'));
  });
}
