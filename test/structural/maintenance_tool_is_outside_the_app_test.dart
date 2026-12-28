// MTOOL: erasing data belongs to the maintenance tool, never to PicPos itself.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/maintenance_setting_keys.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';

Iterable<File> _sources() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

String _path(File f) => f.path.replaceAll(r'\', '/');

void main() {
  test('only the tool reaches the erasing service', () {
    final users = {
      for (final f in _sources())
        if (f.readAsStringSync().contains('data_wipe_service.dart')) _path(f),
    };
    expect(users, {
      'lib/presentation/maintenance/maintenance_app.dart',
      'lib/presentation/maintenance/maintenance_screen.dart',
      'lib/services/maintenance/maintenance_access.dart',
    });
    final starters = {
      for (final f in _sources())
        if (f.readAsStringSync().contains('maintenance_app.dart')) _path(f),
    };
    expect(starters, {'lib/maintenance_main.dart'});
  });

  test('the installers do not ship the tool', () {
    for (final f in ['installer/setup_picpos.iss', 'build_picpos.bat']) {
      expect(File(f).readAsStringSync().toLowerCase(), isNot(contains('maintenance')),
          reason: f);
    }
  });

  test('no other device can write the declaration or the log', () {
    expect(isHostOwnedSettingKey(kProductionStartedAtSettingKey), isTrue);
    expect(isHostOwnedSettingKey(kMaintenanceLogSettingKey), isTrue);
  });

  test('nothing clears the declaration', () {
    final writers = {
      for (final f in _sources())
        if (f.readAsStringSync().contains('kProductionStartedAtSettingKey')) _path(f),
    };
    expect(writers, {
      'lib/core/config/maintenance_setting_keys.dart',
      'lib/services/maintenance/production_start.dart',
      'lib/services/sync/host_owned_setting_keys.dart',
    });
  });
}
