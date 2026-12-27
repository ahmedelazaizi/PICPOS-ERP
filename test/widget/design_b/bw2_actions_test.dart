@Timeout(Duration(minutes: 10))
library;

// B-W1ج — العملاء والموردون والأصناف وبطاقة الصنف بترتيب B: كلُّ فعلٍ يصل
// معالجَه نفسَه من موضعه الجديد، من الغلاف الحقيقيّ على قاعدةٍ في الذاكرة.
//
// اختبارُ إقلاعٍ واحدٌ (مهامُّ إقلاع `MainScreen` ساكنةٌ على مستوى العملية).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/presentation/item_card_picpos/screens/item_card_picpos_screen.dart';
import 'package:picpos_erp/presentation/parties_picpos/screens/parties_picpos_screen.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart';
import 'package:picpos_erp/presentation/products_picpos/widgets/products_table_picpos.dart';
import 'package:picpos_erp/presentation/screens/products/widgets/product_delete_dialog.dart';
import 'package:picpos_erp/presentation/screens/products/widgets/product_edit_dialog.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';

import 'design_b_rig.dart';

void main() {
  testWidgets('أفعالُ الأطراف والأصناف وبطاقة الصنف تعمل', skip: !Platform.isWindows, (
    tester,
  ) async {
    final onError = FlutterError.onError;
    final rig = await DesignBRig.boot(tester);
    // الفيضانُ والأخطاءُ تُسقط الاختبارَ مباشرةً.
    FlutterError.onError = onError;

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await rig.beat(12);
    }

    Future<void> dismiss(Finder inside) async {
      Navigator.of(tester.element(inside.first)).pop();
      await rig.beat(12);
    }

    Finder rowAction(String party, Finder action) => find.descendant(
      of: find.ancestor(of: find.text(party), matching: find.byType(PartyRow)),
      matching: action,
    );

    // ── العملاء ──────────────────────────────────────────────────────────
    await rig.open(ScreenId.customers.navigationIndex);
    const customer = 'مطعم الديوان';
    expect(find.text('سند قبض'), findsWidgets);
    expect(find.text('سند مالي'), findsNothing);

    await tap(rowAction(customer, find.text('سند قبض')));
    expect(find.byType(ReceiptVoucherDialogPicpos), findsOneWidget);
    await dismiss(find.byType(ReceiptVoucherDialogPicpos));

    await tap(rowAction(customer, find.text('كشف حساب')));
    expect(find.byType(PartyStatementPicposScreen), findsOneWidget);
    await dismiss(find.byType(PartyStatementPicposScreen));

    await tap(rowAction(customer, find.byKey(const Key('party-edit'))));
    expect(find.widgetWithText(TextField, customer), findsOneWidget);
    await dismiss(find.widgetWithText(TextField, customer));

    await tap(rowAction(customer, find.byKey(const Key('party-more'))));
    await tap(find.text('حذف'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await dismiss(find.byType(AlertDialog));

    for (final header in const ['تصدير', 'استيراد']) {
      await tap(find.text(header));
      expect(find.byType(AlertDialog), findsOneWidget, reason: header);
      await dismiss(find.byType(AlertDialog));
    }

    // ── الموردون ─────────────────────────────────────────────────────────
    await rig.open(ScreenId.suppliers.navigationIndex);
    expect(find.text('سند قبض'), findsOneWidget, reason: 'العميلُ المورّدُ وحدَه');
    await tap(rowAction('شركة الأفق للتوريدات', find.text('سند صرف')));
    expect(find.byType(PaymentVoucherDialogPicpos), findsOneWidget);
    await dismiss(find.byType(PaymentVoucherDialogPicpos));

    // ── الأصناف ──────────────────────────────────────────────────────────
    await rig.open(ScreenId.products.navigationIndex);
    const item = 'شاي أخضر بالنعناع';
    Finder inPanel(String text) => find.descendant(
      of: find.byType(ProductDetailPanel),
      matching: find.text(text),
    );
    expect(inPanel(item), findsNothing);
    await tap(find.text(item));
    expect(inPanel(item), findsOneWidget, reason: 'نقرُ الصفّ يبدّل اللوحة');
    expect(find.textContaining('تم تحديد'), findsNothing);

    await tap(find.byKey(const Key('product-edit')));
    expect(find.byType(ProductEditDialog), findsOneWidget);
    await dismiss(find.byType(ProductEditDialog));

    await tap(find.byKey(const Key('product-barcode')));
    expect(find.byType(Dialog), findsOneWidget);
    await dismiss(find.byType(Dialog));

    await tap(find.byKey(const Key('product-delete')));
    expect(find.byType(ProductDeleteDialog), findsOneWidget);
    await dismiss(find.byType(ProductDeleteDialog));

    expect(inPanel('استثناء من قفل التصنيف'), findsOneWidget);
    await tap(find.byKey(const Key('product-lock')));
    // رسالةُ النجاح لا تظهر إلّا إن وصل الزرُّ `updateProduct` بقيمةِ قفلٍ مقلوبة.
    // ولا يُتحقَّق من تبدّل الزرّ: كتابةُ الجدول لا تحمل `isLocked` (عيبٌ سابق).
    expect(find.textContaining('تم استثناء الصنف'), findsOneWidget);

    await tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('قهوة تركية وسط'),
          matching: find.byType(InkWell),
        ),
        matching: find.byType(Checkbox),
      ),
    );
    expect(find.textContaining('تم تحديد'), findsOneWidget);
    expect(inPanel(item), findsOneWidget, reason: 'المربّعُ لا يبدّل اللوحة');

    // ── بطاقة الصنف ──────────────────────────────────────────────────────
    await rig.open(ScreenId.itemCard.navigationIndex);
    await tester.enterText(
      find.descendant(
        of: find.byType(ItemCardPicposScreen),
        matching: find.byType(TextField),
      ),
      'P-1002',
    );
    await rig.beat(8);
    await tap(find.byType(ListTile).first);
    expect(find.byKey(const ValueKey('item-section-نظرة عامة')), findsOneWidget);
    await tap(find.byKey(const ValueKey('item-toc-مواقع المخزون')));
    expect(find.byKey(const ValueKey('item-section-مواقع المخزون')), findsOneWidget);
    await tap(find.byKey(const Key('item_full_edit')));
    expect(find.byType(ProductEditDialog), findsOneWidget);
    await dismiss(find.byType(ProductEditDialog));

    await rig.close();
  });
}
