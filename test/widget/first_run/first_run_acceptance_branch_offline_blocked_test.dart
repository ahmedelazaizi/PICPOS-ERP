// حالة القبول 4 (فرع غير متصل قبل المزامنة): تفشل المزامنة الأولى ⇒ شرح واضح، «التالي»
// مفعَّلٌ لكنّ النقر يُبقي الخطوة ويُظهر first_run_error، ولا setup_completed. وعند عودة الاتصال تنجح الإعادة ويُكمل المسار.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';

import 'first_run_test_kit.dart';

/// «التالي» مفعَّلٌ دائماً: النقرُ والخطوةُ غيرُ صالحةٍ يُبقي الخطوةَ ويُظهر
/// `first_run_error (بدل التعطيل القديم).
void expectBlockedError(WidgetTester tester, FirstRunHarness h) {
  expect(find.byKey(const Key('first_run_error')), findsOneWidget);
  expect(h.container.read(firstRunControllerProvider).error, isNotNull);
}

Future<void> expectStaysOnClick(
  WidgetTester tester,
  FirstRunHarness h,
  FilledButton Function() next,
) async {
  expect(next().onPressed, isNotNull, reason: 'مفعَّل دائماً');
  final before = h.container.read(firstRunControllerProvider).draft.step;
  await tapKey(tester, 'first_run_next');
  expect(h.container.read(firstRunControllerProvider).draft.step, before,
      reason: 'النقر يُبقي الخطوة');
  expectBlockedError(tester, h);
}

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  testWidgets('بلا اتصال: المزامنة لا تتقدّم ولا يكتمل الإعداد', (tester) async {
    useLocale(english: false);
    final h = FirstRunHarness();
    h.persistence.branches = [testBranch(7, 'فرع عمّان', 'AMM')];
    await h.pump(tester);
    await tapKey(tester, 'first_run_path_branch');
    await tapKey(tester, 'first_run_next');
    await enterKey(tester, 'first_run_link_endpoint', '192.168.1.10');
    await enterKey(tester, 'first_run_link_device', 'POS-1');
    await enterKey(tester, 'first_run_link_code', 'ABCD2345');
    await tapKey(tester, 'first_run_link_connect');
    await tester.pump(const Duration(milliseconds: 50));
    await tapKey(tester, 'first_run_next'); // storage
    await tapKey(tester, 'first_run_next'); // firstSync

    h.link.online = false;
    await tapKey(tester, 'first_run_sync_start');
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('first_run_sync_offline')), findsOneWidget);
    expect(find.textContaining('دون اتصال بالسيرفر الرئيسي'), findsWidgets);
    FilledButton next() =>
        tester.widget<FilledButton>(find.byKey(const Key('first_run_next')));
    expect(next().onPressed, isNotNull, reason: 'مفعَّل دائماً');
    await tapKey(tester, 'first_run_next');
    expect(find.byKey(const Key('first_run_sync_start')), findsOneWidget,
        reason: 'بقي على المزامنة');
    expectBlockedError(tester, h);
    expect(h.events, isNot(contains('save:setup_completed')));
    expect(h.events, isNot(contains('mode:client')));

    // عودة الاتصال: تنجح الإعادة ويُفتح التقدّم.
    h.link.online = true;
    await tapKey(tester, 'first_run_sync_start');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('first_run_sync_offline')), findsNothing);
    expect(find.byKey(const Key('first_run_error')), findsNothing,
        reason: 'نجاح المزامنة يمسح الخطأ');
    final step = h.container.read(firstRunControllerProvider).draft.step;
    await tapKey(tester, 'first_run_next');
    expect(h.container.read(firstRunControllerProvider).draft.step, step + 1,
        reason: 'بعد نجاح المزامنة يتقدّم النقر');
    expect(h.link.syncCalls, 2);
    await h.teardown(tester);
  });

  testWidgets('فشل المزامنة نفسها (اتصال سليم) لا يرفع علم المزامنة', (tester) async {
    useLocale(english: false);
    final h = FirstRunHarness();
    await h.pump(tester);
    await tapKey(tester, 'first_run_path_branch');
    await tapKey(tester, 'first_run_next');
    await enterKey(tester, 'first_run_link_endpoint', '192.168.1.10');
    await enterKey(tester, 'first_run_link_device', 'POS-1');
    await enterKey(tester, 'first_run_link_code', 'ABCD2345');
    await tapKey(tester, 'first_run_link_connect');
    await tester.pump(const Duration(milliseconds: 50));
    await tapKey(tester, 'first_run_next');
    await tapKey(tester, 'first_run_next');
    h.link.syncOk = false;
    await tapKey(tester, 'first_run_sync_start');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('sync failed'), findsOneWidget);
    FilledButton next() =>
        tester.widget<FilledButton>(find.byKey(const Key('first_run_next')));
    await expectStaysOnClick(tester, h, next);
    await h.teardown(tester);
  });

  testWidgets('رمز إقران خاطئ لا يربط ولا يفتح المزامنة', (tester) async {
    useLocale(english: false);
    final h = FirstRunHarness();
    h.link.pairOk = false;
    await h.pump(tester);
    await tapKey(tester, 'first_run_path_branch');
    await tapKey(tester, 'first_run_next');
    await enterKey(tester, 'first_run_link_endpoint', '192.168.1.10');
    await enterKey(tester, 'first_run_link_device', 'POS-1');
    await enterKey(tester, 'first_run_link_code', 'WRONG123');
    await tapKey(tester, 'first_run_link_connect');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('bad code'), findsOneWidget);
    expect(find.byKey(const Key('first_run_link_badge')), findsNothing);
    FilledButton next() =>
        tester.widget<FilledButton>(find.byKey(const Key('first_run_next')));
    await expectStaysOnClick(tester, h, next);
    await h.teardown(tester);
  });
}