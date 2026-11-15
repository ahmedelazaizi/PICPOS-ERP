// Reusable POS (PicPos quick-sale screen) interactions, text/hint driven.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

/// The scan/barcode input (hint starts with «امسح الباركود»).
Finder barcodeField() => find.byWidgetPredicate((w) =>
    w is TextField && (w.decoration?.hintText ?? '').contains('امسح'));

/// Types [code] in the barcode field and presses Enter.
Future<void> scanCode(WidgetTester tester, VisualEnv env, String code) async {
  await env.waitFor(tester, barcodeField(), what: 'barcode field');
  await tester.tap(barcodeField().first, warnIfMissed: false);
  await env.pumpFor(tester, const Duration(milliseconds: 200));
  await tester.enterText(barcodeField().first, code);
  await env.pumpFor(tester, const Duration(milliseconds: 150));
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await env.pumpFor(tester, const Duration(milliseconds: 900));
}

/// Taps the «دفع F4» button.
Future<void> pressPay(WidgetTester tester, VisualEnv env) =>
    env.tapText(tester, 'دفع F4', settle: const Duration(seconds: 1));

/// Taps the «حفظ F2» button.
Future<void> pressSave(WidgetTester tester, VisualEnv env) =>
    env.tapText(tester, 'حفظ F2', settle: const Duration(seconds: 1));

/// Pays [method] through the real payment dialog: 'cash' | 'card' | 'credit'.
/// For cash also confirms the tendering dialog; for credit selects [customerName].
Future<void> completePayment(WidgetTester tester, VisualEnv env, String method,
    {String? customerName}) async {
  await env.waitFor(tester, find.text('إتمام البيع'), what: 'payment dialog');
  await env.shot(tester, 'payment_dialog_$method');
  switch (method) {
    case 'cash':
      await env.tapText(tester, 'نقدي', index: 0);
      await env.tapText(tester, 'إتمام الدفع',
          settle: const Duration(seconds: 1));
      await env.waitFor(tester, find.text('الدفع نقدي'), what: 'cash tendering');
      await env.shot(tester, 'cash_tendering');
      await env.tapText(tester, 'تأكيد الدفع',
          settle: const Duration(seconds: 2));
      await openShiftIfPrompted(tester, env);
    case 'card':
      await env.tapText(tester, 'بطاقة (بنك)');
      await env.tapText(tester, 'إتمام الدفع',
          settle: const Duration(seconds: 2));
    case 'credit':
      await env.tapText(tester, 'آجل');
      await env.shot(tester, 'credit_chip_selected');
      // customer picker
      await env.tapText(tester, 'اختر العميل');
      await env.pumpFor(tester, const Duration(milliseconds: 500));
      await env.shot(tester, 'credit_customer_picker');
      await env.tapText(tester, customerName!);
      await env.tapText(tester, 'تسجيل آجل',
          settle: const Duration(seconds: 2));
  }
}

/// Admin has no auto-opened shift: the first cash sale shows «افتتاح وردية جديدة».
/// Accepts it with opening balance 0 (this is the "open shift" step of the journey).
Future<void> openShiftIfPrompted(WidgetTester tester, VisualEnv env) async {
  await env.pumpFor(tester, const Duration(milliseconds: 800));
  if (find.text('افتتاح وردية جديدة').evaluate().isNotEmpty) {
    await env.shot(tester, 'open_shift_prompt');
    await env.tapText(tester, 'بدء الوردية', settle: const Duration(seconds: 3));
    env.log('shift opened via prompt');
  }
}

/// Sidebar screen search («ابحث عن شاشة أو ما بداخلها…»): types [query] and taps
/// the first result whose text equals [result] (defaults to the query).
Future<void> navigateViaSearch(WidgetTester tester, VisualEnv env, String query,
    {String? result, int resultIndex = 1, String tag = 'x'}) async {
  final field = find.byWidgetPredicate((w) =>
      w is TextField && (w.decoration?.hintText ?? '').contains('ابحث عن شاشة'));
  await env.waitFor(tester, field, what: 'sidebar search');
  await tester.tap(field.first, warnIfMissed: false);
  await env.pumpFor(tester, const Duration(milliseconds: 300));
  await tester.enterText(field.first, query);
  await env.pumpFor(tester, const Duration(milliseconds: 900));
  await env.shot(tester, 'nav_search_$tag');
  await env.dumpTexts(tester, 'nav_search_$tag');
  final target = find.text(result ?? query);
  await env.waitFor(tester, target, what: 'nav result ${result ?? query}');
  await tester.tap(target.at(resultIndex.clamp(0, target.evaluate().length - 1)),
      warnIfMissed: false);
  await env.pumpFor(tester, const Duration(seconds: 3));
}

/// Taps the occurrence of [text] whose centre is above [maxY] (e.g. the top-bar
/// «إغلاق الوردية» button rather than the sidebar entry with the same label).
Future<void> tapTextAbove(WidgetTester tester, VisualEnv env, String text, double maxY,
    {Duration settle = const Duration(seconds: 2)}) async {
  await env.waitFor(tester, find.text(text), what: 'text "$text"');
  final matches = find.text(text).evaluate().toList();
  for (var i = 0; i < matches.length; i++) {
    final c = tester.getCenter(find.text(text).at(i));
    if (c.dy < maxY) {
      await tester.tap(find.text(text).at(i), warnIfMissed: false);
      await env.pumpFor(tester, settle);
      return;
    }
  }
  throw StateError('no "$text" above y=$maxY');
}

/// Taps the occurrence of [text] whose centre lies inside [region] (global coords).
Future<void> tapTextIn(WidgetTester tester, VisualEnv env, String text, Rect region,
    {Duration settle = const Duration(seconds: 2)}) async {
  await env.waitFor(tester, find.text(text), what: 'text "$text"');
  final n = find.text(text).evaluate().length;
  for (var i = 0; i < n; i++) {
    final c = tester.getCenter(find.text(text).at(i));
    if (region.contains(c)) {
      await tester.tap(find.text(text).at(i), warnIfMissed: false);
      await env.pumpFor(tester, settle);
      return;
    }
  }
  throw StateError('no "$text" inside $region');
}

/// The Switch that belongs to the settings row titled [title] (nearest ancestor
/// that contains a Switch), or null.
Finder? switchInRowOf(WidgetTester tester, String title) {
  final anc = find.ancestor(of: find.text(title), matching: find.byType(Row));
  for (final e in anc.evaluate()) {
    final inRow = find.descendant(
        of: find.byElementPredicate((x) => identical(x, e)),
        matching: find.byType(Switch));
    if (inRow.evaluate().isNotEmpty) return inRow.first;
  }
  return null;
}

/// Waits (pumping) until the sink has at least [n] pulses, or [timeout] passes.
Future<void> waitForPulses(WidgetTester tester, VisualEnv env, int n,
    {Duration timeout = const Duration(seconds: 20)}) async {
  final end = DateTime.now().add(timeout);
  while (env.pulses.length < n && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}
