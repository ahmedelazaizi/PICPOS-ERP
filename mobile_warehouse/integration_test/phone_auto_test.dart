import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/app.dart';
import 'package:picpos_warehouse/session/wh_session.dart';
import 'package:picpos_warehouse/store/wh_item_catalog.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import '../../tool/phone_e2e/dart/phone_driver.dart';
import 'support/warehouse_smoke.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final output = Directory('${Directory.systemTemp.path}/phone_auto');
  tearDownAll(() async {
    output.createSync(recursive: true);
    await File('${output.path}/done.json').writeAsString(
      jsonEncode({
        'frameworkPassed':
            binding.results.isNotEmpty &&
            binding.results.values.every((value) => value == 'success'),
      }),
      flush: true,
    );
    // ignore: avoid_print
    print('PHONE_AUTO_DONE');
  });
  testWidgets(
    'PG-backed warehouse pairing, PIN and stock smoke',
    (tester) async {
      final config = await readPhoneConfig();
      expect(config['journeys'], ['warehouse']);
      final local = WhLocalStore.memory();
      final session = WhSession(
        MemorySecretStore(),
        catalog: WhItemCatalog(local.store),
      );
      await session.restore();
      await tester.pumpWidget(
        PicPosWarehouseApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          session: session,
          store: local,
        ),
      );
      final d = PhoneDriver(tester, output: output);
      await d.journey('warehouse', () => warehouseSmoke(d, config));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      session.dispose();
      expect(d.results.single['status'], 'PASS');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
