@Timeout(Duration(minutes: 10))
library;

// B-W3 (مسار bw4) — الرئيسية وأرصدة المخزون والخزينة بترتيب B: كلُّ فعلٍ ظاهرٌ
// ويُنقَر عند 1100×700 وعند 1366×768، من الغلاف الحقيقيّ على قاعدةٍ في الذاكرة.
//
// اختبارُ إقلاعٍ واحدٌ (مهامُّ إقلاع `MainScreen` ساكنةٌ على مستوى العملية).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_fab.dart';
import 'package:picpos_erp/presentation/picpos_shell/b/picpos_b.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';

import 'design_b_rig.dart';

void main() {
  testWidgets('أفعالُ الرئيسية والمخزون والخزينة تُنقَر', skip: !Platform.isWindows,
      (tester) async {
    final onError = FlutterError.onError;
    final rig = await DesignBRig.boot(tester);
    // الفيضانُ والأخطاءُ تُسقط الاختبارَ مباشرةً.
    FlutterError.onError = onError;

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

    for (final size in designBSizes) {
      await rig.show(size: size);

      // ── الرئيسية ────────────────────────────────────────────────────────
      await rig.open(ScreenId.dashboard.navigationIndex);
      await rig.beat(16);
      for (final key in const [
        'home_action_sales',
        'home_action_add_product',
        'home_action_purchases',
        'home_action_reports',
        'home_action_sales_returns',
        'home_action_purchase_returns',
        'home_action_inventory',
        'home_action_manufacturing',
        'home_branch_dropdown',
      ]) {
        expect(find.byKey(Key(key)).hitTestable(), findsOneWidget,
            reason: '$key @ $size');
      }
      for (final label in const ['أمس', 'الشهر', 'السنة', 'اليوم']) {
        await tap(find.text(label));
      }
      expect(find.widgetWithText(TextButton, 'إخفاء').hitTestable(),
          findsOneWidget);
      await tap(find.byKey(const Key('home_action_inventory')));

      // ── أرصدة المخزون ───────────────────────────────────────────────────
      await rig.beat(16);
      expect(find.text('حركة الأصناف'), findsOneWidget);
      for (final tooltip in const ['تسوية الجرد', 'طباعة باركود']) {
        expect(find.byTooltip(tooltip).first.hitTestable(), findsOneWidget,
            reason: '$tooltip @ $size');
      }
      expect(find.byTooltip('تحديد الموقع').first.hitTestable(),
          findsOneWidget);
      await tester.tap(find.byTooltip('تسوية الجرد').first);
      await rig.beat(12);
      expect(find.text('حفظ التسوية'), findsOneWidget);
      await dismiss(find.byType(AlertDialog));
      await tap(find.text('مشروبات ساخنة').first);
      await tap(find.text('كل التصنيفات'));
      await tap(find.text('نواقص المخزون'));
      await tap(find.text('نواقص المخزون'));
      await tap(find.text('حركة الأصناف'));
      await tap(find.text('أرصدة المستودع'));

      // ── إغلاق الوردية ──────────────────────────────────────────────────
      await rig.open(ScreenId.shiftClose.navigationIndex);
      await rig.beat(16);
      expect(find.text('ورديات سابقة'), findsOneWidget);
      for (final finder in [
        find.text('فتح وردية'),
        find.text('عرض كل الورديات'),
        find.byTooltip('تحديث'),
      ]) {
        expect(finder.hitTestable(), findsOneWidget,
            reason: '$finder @ $size');
      }

      // ── سجلُّ العمليات: الفلاترُ عمودٌ جانبيّ ──────────────────────────
      await rig.open(ScreenId.activityLog.navigationIndex);
      await rig.beat(16);
      Finder filter(String label) => find.descendant(
            of: find.byType(PicPosSidebarLayout),
            matching: find.text(label),
          );
      await tap(filter('المبيعات'));
      await tap(filter('المبيعات').first);
      await tap(filter('بحث'));
      await tap(filter('مسح الفلاتر'));
      await tap(find.text('زمني'));
      await tap(find.text('قائمة'));

      // ── سندا الإدخال والإخراج ──────────────────────────────────────────
      for (final screen in [
        ScreenId.inventoryBonds,
        ScreenId.inventoryIssueBond,
      ]) {
        await rig.open(screen.navigationIndex);
        await rig.beat(16);
        expect(find.byTooltip('حفظ السند').hitTestable(), findsOneWidget,
            reason: '$screen @ $size');
        // RTL: نهايةُ الشريط يسارُ النافذة، وهناك زرُّ المساعد العائم.
        expect(tester.getRect(find.byTooltip('حفظ السند')).left,
            greaterThanOrEqualTo(kAssistantFabClearance),
            reason: '$screen @ $size');
        await tap(find.text('إضافة صنف'));
        expect(find.text('بحث عن صنف'), findsOneWidget);
        await dismiss(find.byType(AlertDialog));
      }

      // ── الخزينة ─────────────────────────────────────────────────────────
      await rig.open(ScreenId.treasury.navigationIndex);
      await rig.beat(16);
      Finder action(String label) =>
          find.widgetWithText(OutlinedButton, label);
      await tap(action('مراجعة الأرصدة'));
      expect(find.text('إعادة الفحص'), findsOneWidget);
      await tap(find.text('إغلاق').last);
      await tap(action('سند قبض'));
      expect(find.byType(ReceiptVoucherDialogPicpos), findsOneWidget);
      await dismiss(find.byType(ReceiptVoucherDialogPicpos));
      for (final label in const ['سند صرف', 'إدارة الصناديق']) {
        expect(action(label).hitTestable(), findsOneWidget,
            reason: '$label @ $size');
      }
      for (final label in const [
        'تحويل كليك',
        'تدفقات نقدية',
      ]) {
        await tap(find.text(label));
      }
      // التبويبُ الأوّلُ يعيد عمودَ الصناديق.
      tester.widget<TabBarView>(find.byType(TabBarView).last).controller!.index =
          0;
      await rig.beat(12);
    }

    await rig.close();
  });
}
