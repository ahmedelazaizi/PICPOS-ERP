@Timeout(Duration(minutes: 10))
library;

// B-W3 — قوائمُ فواتير المبيعات والمشتريات ومرتجعاتهما بترتيب B: كلُّ فعلٍ
// ظاهرٌ ويُنقَر في لوحة المختار عند 1100×700، من الغلاف الحقيقيّ على قاعدةٍ في
// الذاكرة.
//
// اختبارُ إقلاعٍ واحدٌ (مهامُّ إقلاع `MainScreen` ساكنةٌ على مستوى العملية).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_screen.dart';
import 'package:picpos_erp/presentation/sales_returns_picpos/screens/sales_returns_picpos_screen.dart';

import 'bw3_seed.dart';
import 'design_b_rig.dart';

void main() {
  testWidgets('أفعالُ القوائم الأربع تُنقَر من لوحة المختار',
      skip: !Platform.isWindows, (tester) async {
    final onError = FlutterError.onError;
    final rig = await DesignBRig.boot(tester);
    // الفيضانُ والأخطاءُ تُسقط الاختبارَ مباشرةً.
    FlutterError.onError = onError;
    await seedBw3(tester, rig);
    await rig.show(size: designBSizes.last);

    Future<void> tap(Finder finder) async {
      // يفشل الاختبارُ إن غطّى شيءٌ الزرَّ أو خرج من النافذة.
      expect(finder.hitTestable(), findsOneWidget, reason: '$finder');
      await tester.tap(finder);
      await rig.beat(12);
    }

    Future<void> dismiss(Finder inside) async {
      Navigator.of(tester.element(inside.first)).pop();
      await rig.beat(12);
    }

    // ── فواتيرُ المبيعات ─────────────────────────────────────────────────
    await rig.open(ScreenId.salesInvoices.navigationIndex);
    await tap(find.byKey(const Key('sales_panel_view')));
    expect(find.byType(AlertDialog), findsOneWidget);
    await dismiss(find.byType(AlertDialog));
    for (final key in const [
      'sales_panel_print',
      'sales_panel_whatsapp',
    ]) {
      expect(find.byKey(Key(key)).hitTestable(), findsOneWidget, reason: key);
    }
    // نقرُ سطرٍ آخر يبدّل اللوحة.
    await tap(find.text('SINV-1178'));
    expect(find.textContaining('#SINV-1178'), findsOneWidget);
    // التحديدُ الجماعيّ يبدّل اللوحةَ بأفعاله.
    await tap(find.byType(Checkbox).at(1));
    for (final label in const [
      'إلغاء التحديد',
      'طباعة المحددة',
    ]) {
      expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
    }
    await tap(find.text('إلغاء التحديد'));
    expect(find.byKey(const Key('sales_panel_view')), findsOneWidget);

    // ── فواتيرُ المشتريات ────────────────────────────────────────────────
    await rig.open(ScreenId.purchases.navigationIndex);
    for (final key in const ['purchase_panel_print', 'purchase_panel_edit']) {
      expect(find.byKey(Key(key)).hitTestable(), findsOneWidget, reason: key);
    }
    await tap(find.byKey(const Key('purchase_panel_view')));
    expect(find.byType(AlertDialog), findsOneWidget);
    await dismiss(find.byType(AlertDialog));
    await tap(find.byType(Checkbox).at(1));
    await tap(find.text('حذف المحددة'));
    expect(find.text('تأكيد الحذف المجمع'), findsOneWidget);
    await tap(find.text('إلغاء'));
    await tap(find.text('إلغاء التحديد'));

    // ── المرتجعان: قائمةٌ ولوحةٌ ثمّ النموذج ────────────────────────────
    for (final (screen, form) in [
      (ScreenId.salesReturns, SalesReturnsPicposScreen),
      (ScreenId.purchaseReturns, PurchaseReturnsPicposScreen),
    ]) {
      await rig.open(screen.navigationIndex);
      await tap(find.text('D-${screen == ScreenId.salesReturns ? 1 : 2}'));
      for (final key in const [
        'return_row_view',
        'return_row_edit',
        'return_row_approve',
        'return_row_delete',
      ]) {
        expect(find.byKey(Key(key)).hitTestable(), findsOneWidget,
            reason: '$screen $key');
      }
      await tap(find.byKey(const Key('return_row_delete')));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tap(find.text('تراجع'));

      await tap(find.byKey(const Key('return_records_new')));
      expect(find.byType(form), findsOneWidget);
      for (final key in const [
        'picpos_return_invoice_picker',
        'picpos_return_reason',
        'picpos_return_approve',
        'picpos_return_save_draft',
        'picpos_return_back',
      ]) {
        expect(find.byKey(Key(key)).hitTestable(), findsOneWidget,
            reason: '$screen $key');
      }
      await tap(find.byKey(const Key('picpos_return_back')));
    }

    await rig.close();
  });
}
