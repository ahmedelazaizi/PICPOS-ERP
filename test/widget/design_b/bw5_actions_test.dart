@Timeout(Duration(minutes: 10))
library;

// B-W4 (مسار bw5) — آخرُ شاشات «لايت» بترتيب B: كلُّ فعلٍ ظاهرٌ ويُنقَر عند
// 1100×700 وعند 1366×768، من الغلاف الحقيقيّ على قاعدةٍ في الذاكرة.
//
// اختبارُ إقلاعٍ واحدٌ (مهامُّ إقلاع `MainScreen` ساكنةٌ على مستوى العملية).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_fab.dart';
import 'package:picpos_erp/presentation/users_picpos/screens/users_management_picpos_screen.dart';

import 'bw5_seed.dart';
import 'design_b_rig.dart';

void main() {
  testWidgets('أفعالُ شاشات bw5 تُنقَر', skip: !Platform.isWindows,
      (tester) async {
    final onError = FlutterError.onError;
    final rig = await DesignBRig.boot(tester);
    await seedBw5(tester, rig);
    // الفيضانُ والأخطاءُ تُسقط الاختبارَ مباشرةً.
    FlutterError.onError = onError;

    Finder key(String value) => find.byKey(Key(value));

    void hittable(Finder finder, Size size) => expect(
          finder.hitTestable(),
          findsOneWidget,
          // يفشل الاختبارُ إن غطّى شيءٌ الزرَّ أو خرج من النافذة.
          reason: '$finder @ $size',
        );

    Future<void> tap(Finder finder) async {
      expect(finder.hitTestable(), findsOneWidget, reason: '$finder');
      await tester.tap(finder);
      await rig.beat(12);
    }

    Future<void> dismiss(Finder inside) async {
      expect(inside, findsWidgets);
      Navigator.of(tester.element(inside.first)).pop();
      await rig.beat(12);
    }

    Future<void> open(ScreenId screen) async {
      await rig.open(screen.navigationIndex);
      await rig.beat(16);
    }

    for (final size in designBSizes) {
      await rig.show(size: size);

      // ── التصنيفات ──────────────────────────────────────────────────────
      await open(ScreenId.categories);
      await tap(find.text('مشروبات ساخنة').first);
      for (final k in const [
        'category_edit',
        'category_lock',
        'category_exclude',
        'category_pos_visibility',
        'category_scale',
        'category_delete',
      ]) {
        hittable(key(k), size);
      }
      await tap(key('category_edit'));
      await dismiss(find.byType(AlertDialog));
      await tap(key('category_delete'));
      await dismiss(find.byType(AlertDialog));
      await tap(find.text('ترتيب'));
      hittable(find.byTooltip('تحريك لأسفل').first, size);
      hittable(find.text('حفظ الترتيب'), size);
      await tap(find.text('إلغاء'));

      // ── سندُ التحويل ───────────────────────────────────────────────────
      await open(ScreenId.stockTransfer);
      hittable(key('transfer_submit'), size);
      // RTL: نهايةُ الشريط يسارُ النافذة، وهناك زرُّ المساعد العائم.
      expect(tester.getRect(key('transfer_submit')).left,
          greaterThanOrEqualTo(kAssistantFabClearance));
      await tap(find.text('إضافة صنف للتحويل'));
      await tap(find.text('قهوة تركية وسط').last);
      final remove = find.descendant(
        of: find.byType(DataTable),
        matching: find.byIcon(PhosphorIconsBold.trash),
      );
      await tap(remove);
      await tap(find.text('قائمة التحويلات'));
      hittable(find.byTooltip('تحديث'), size);
      await tap(find.text('تحويل جديد'));

      // ── المستودعات ─────────────────────────────────────────────────────
      await open(ScreenId.warehousesLocations);
      for (final label in const ['بطاقة المستودع', 'تعديل', 'إضافة موقع']) {
        hittable(find.widgetWithText(OutlinedButton, label), size);
      }
      hittable(find.widgetWithText(FilledButton, 'إضافة مستودع'), size);
      await tap(find.widgetWithText(OutlinedButton, 'إضافة موقع'));
      await dismiss(find.byType(TextField));

      await open(ScreenId.warehouseCard);
      for (final label in const ['تعديل', 'تعطيل', 'إضافة موقع']) {
        hittable(find.widgetWithText(OutlinedButton, label), size);
      }

      // ── العروض ─────────────────────────────────────────────────────────
      await open(ScreenId.offers);
      for (final k in const [
        'offer_action_edit',
        'offer_action_toggle',
        'offer_action_print_barcode',
        'offer_action_delete',
      ]) {
        hittable(key(k), size);
      }
      await tap(key('offer_action_delete'));
      await tap(find.text('إلغاء'));

      // ── عروضُ الأسعار ──────────────────────────────────────────────────
      await open(ScreenId.quotations);
      for (final k in const [
        'quotation_convert',
        'quotation_print',
        'quotation_edit',
        'quotation_delete',
      ]) {
        hittable(key(k), size);
      }
      await tap(key('quotation_delete'));
      await tap(find.text('إلغاء'));

      // ── الإعدادات ──────────────────────────────────────────────────────
      await open(ScreenId.settings);
      await tap(find.text('المستخدمون والأمان').first);

      // ── المستخدمون (تُفتح من الإعدادات) ────────────────────────────────
      final navigator = Navigator.of(tester.element(find.byType(Scaffold).first));
      navigator.push(MaterialPageRoute<void>(
          builder: (_) => const UsersManagementPicposScreen()));
      await rig.beat(24);
      hittable(key('user-add'), size);
      final actions = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          RegExp(r'^user-(edit|password|pin|toggle|lock|branches|warehouses|delete)-\d+$')
              .hasMatch((w.key! as ValueKey<String>).value));
      expect(actions, findsNWidgets(8));
      expect(actions.hitTestable(), findsNWidgets(8), reason: '$size');
      navigator.pop();
      await rig.beat(12);
    }
    await rig.close();
  });
}
