import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:picpos_van/app.dart';
import 'package:picpos_van/data/cloud_api.dart';
import 'package:picpos_van/data/local_store.dart';
import 'package:picpos_van/state/app_controller.dart';
import '../../tool/phone_e2e/dart/phone_driver.dart';
import 'support/van_smoke.dart';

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
    'PG cloud van pairing, route, catalog and search smoke',
    (tester) async {
      final config = await readPhoneConfig();
      expect(config['journeys'], ['van']);
      final controller = AppController(
        store: MemoryLocalStore(),
        api: HttpCloudApi(),
      );
      await controller.init();
      await tester.pumpWidget(PicposVanApp(controller: controller));
      final d = PhoneDriver(tester, output: output);
      await d.journey('van', () => vanSmoke(d, config));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      controller.dispose();
      expect(d.results.single['status'], 'PASS');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
