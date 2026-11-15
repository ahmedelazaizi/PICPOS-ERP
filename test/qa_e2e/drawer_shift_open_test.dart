// فتح الدرج عند فتح الوردية: صفرُ نبضاتٍ افتراضياً، ونبضةٌ واحدة عند تفعيل
// الإعداد الخاصّ بالجهاز `pos_open_drawer_on_shift_open`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/services/cash_drawer_service.dart';
import 'package:picpos_erp/services/cash_drawer_service_io.dart';
import 'package:picpos_erp/services/cash_drawer_voucher_trigger.dart';

class _Settings implements ISettingsRepository {
  _Settings(this.values);
  final Map<String, String> values;

  @override
  Future<String?> getSetting(String key) async => values[key];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  late int pulses;

  setUp(() {
    pulses = 0;
    CashDrawerService.debugFactory = () => CashDrawerServiceIO();
    CashDrawerServiceIO.rawSink = (printer, bytes) async {
      pulses++;
      return true;
    };
    addTearDown(() {
      CashDrawerService.debugFactory = null;
      CashDrawerServiceIO.rawSink = null;
    });
  });

  Future<void> run(WidgetTester tester, Map<String, String> settings) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(_Settings(settings)),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => openDrawerAfterConfiguredShiftOpen(ref, context),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('shift open pulses 0 by default', (tester) async {
    await run(tester, {});
    expect(pulses, 0);
  });

  testWidgets('shift open pulses 1 when the setting is on', (tester) async {
    await run(tester, {'pos_open_drawer_on_shift_open': 'true'});
    expect(pulses, 1);
  });
}
