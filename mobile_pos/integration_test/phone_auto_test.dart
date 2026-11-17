import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/app.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../../tool/phone_e2e/dart/phone_driver.dart';
import 'support/cashier_journeys.dart';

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
        'tests': binding.results.map((key, value) => MapEntry(key, '$value')),
      }),
      flush: true,
    );
    // ignore: avoid_print
    print('PHONE_AUTO_DONE');
  });
  testWidgets(
    'PG-backed cashier phone journeys',
    (tester) async {
      final config = await readPhoneConfig();
      final selected = (config['journeys'] as List).cast<String>();
      expect(selected, isNotEmpty);
      expect(selected.every(cashierJourneys.contains), isTrue);
      final local = PosHoldsStore.memory();
      final session = PosSession(
        MemorySecretStore(),
        holdsStoreFactory: (_) async => local,
      );
      // Real widget tree and pinned LAN transport; private in-memory test storage
      // deliberately avoids the installed app's pairing, sequence and cart DB.
      await tester.pumpWidget(
        PicPosPosApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          session: session,
        ),
      );
      final d = PhoneDriver(tester, output: output);
      final flow = CashierJourneys(d);
      final ready = await d.journey(
        'pair_login',
        () => flow.pairAndLogin(config),
      );
      if (ready) {
        final shifted = await d.journey('shift', flow.openShift);
        if (shifted) {
          for (final method in paymentLabels.keys.where(selected.contains)) {
            if (!await d.journey(method, () => flow.pay(method))) break;
          }
          if (selected.contains('trial')) {
            await d.journey('trial', flow.trialLimit);
          }
          if (selected.contains('credit')) {
            await d.journey('credit', flow.creditRejected);
          }
          if (selected.contains('returndenied')) {
            await d.journey('returndenied', flow.returnRejected);
          }
          if (selected.contains('arabic')) {
            await d.journey('arabic', flow.arabicSearch);
          }
          if (selected.contains('return')) {
            await d.journey('return', flow.returnCash);
          }
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      session.dispose();
      expect(d.results.where((r) => r['status'] != 'PASS'), isEmpty);
      expect(
        d.results.map((r) => r['journey']),
        containsAll(selected),
        reason:
            'A failed prerequisite must not silently skip requested coverage',
      );
    },
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
