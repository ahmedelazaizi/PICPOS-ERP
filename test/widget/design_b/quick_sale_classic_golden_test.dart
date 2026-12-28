@Tags(['golden'])
@Timeout(Duration(minutes: 20))
library;

// حارسُ البيع السريع بكسلاً: الشاشةُ وحواراتُها مفتوحةً من كتالوج الشاشات
// الفعليّ. أيُّ فرقٍ يعني أنّ تغييراً — في الأساس المشترك أو الشاشة — وصل إليها.
//
// المرجعُ الحاليُّ هو التصميمُ الجديد (قرارُ المالك ألغى «اعتماد التصميم القديم
// بدون أي تعديل»). والحواراتُ ما زالت بثيم `QuickSaleClassicScope`.
//
// ⚠️ لا تُحدَّث هذه اللقطات (`--update-goldens`) إلّا لتغييرٍ مقصودٍ في الشكل،
// وبعد النظر في الصور.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/widgets/held_orders_dialog.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_cash_tendering_dialog.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_customer_selection_dialog.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_opening_balance_dialog.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_previous_expenses_dialog.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_previous_invoices_dialog.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_cost_required_dialog.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_invoice_discount_dialog.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_last_invoice_dialog.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_numeric_keypad_dialog.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_offers_dialog.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_one_time_customer.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_shift_conflict_dialog.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/widgets/dialogs/app_confirm_dialog.dart';

import 'design_b_rig.dart';

typedef _Open = void Function(BuildContext context, WidgetRef ref);

final _dialogs = <String, _Open>{
  'keypad': (c, _) => PicPosNumericKeypadDialog.show(
    c,
    title: 'الكمية',
    initialValue: 2,
    decimals: 3,
  ),
  'cash_tendering': (c, _) =>
      PosCashTenderingDialog.showTendered(c, totalAmount: 12.75),
  'discount': (c, _) =>
      showPicPosInvoiceDiscountDialog(c, base: 12.75, currentPercent: 0),
  'one_time_customer': editPicPosOneTimeCustomer,
  'cost_required': (c, _) =>
      showCostRequiredDialog(c, productName: 'قهوة تركية وسط'),
  'offers': (c, _) => PicPosOffersDialog.show(c),
  'last_invoice': (c, _) => PicPosLastInvoiceDialog.show(c),
  'customer_selection': (c, _) =>
      _dialog(c, const PosCustomerSelectionDialog()),
  'held_orders': (c, _) => _dialog(c, HeldOrdersDialog(onRetrieve: (_) {})),
  'previous_expenses': (c, _) => _dialog(c, const PosPreviousExpensesDialog()),
  'previous_invoices': (c, _) => _dialog(
    c,
    PosPreviousInvoicesDialog(
      onEdit: (_) {},
      onReprint: (_) {},
      onPrintKitchen: (_) {},
    ),
  ),
  'opening_balance': (c, _) =>
      _dialog(c, const PosOpeningBalanceDialog(userName: 'أحمد يوسف')),
  'shift_conflict': (c, _) => showPicposShiftConflictDialog(
    c,
    shiftId: 7,
    startedAt: DateTime.now().subtract(const Duration(hours: 5, minutes: 5)),
    userName: 'أحمد يوسف',
  ),
  'cashier_closing': (c, _) => PicposCashierClosingDialog.show(c),
  // حوارٌ مشتركُ الغلاف (`PicPosDialog`): هو ما يثبت أنّ المكوّنَ المشتركَ نفسَه
  // يُرسَم بالقديم حين يُفتح من البيع السريع.
  'customer_receipt': (c, _) => _dialog(c, const ReceiptVoucherDialogPicpos()),
  'confirm': (c, _) => AppConfirmDialog.show(
    c,
    title: 'مسح الفاتورة',
    message: 'سيتم حذف كل أصناف الفاتورة الحالية.',
  ),
};

void _dialog(BuildContext context, Widget dialog) =>
    unawaited(showDialog<void>(context: context, builder: (_) => dialog));

void main() {
  testWidgets('البيع السريع مطابقٌ لمرجعه بكسلاً', skip: designBSkip != null, (
    tester,
  ) async {
    final rig = await DesignBRig.boot(tester);
    final pos = find.byType(PicPosPosScreen);
    final failures = <String>[];

    Future<void> compare(String name, Finder of) async {
      final image = await rig.capture(of: of);
      try {
        await expectLater(
          image,
          matchesGoldenFile('goldens/quick_sale/$name.png'),
        );
      } on TestFailure catch (e) {
        failures.add('$name: ${'${e.message}'.split('\n').take(2).join(' ')}');
      }
    }

    await rig.open(AppScreen.pos.value);
    // تنبيهُ الوردية عند الدخول (إن ظهر) ليس من المشهد.
    while (find.byType(Dialog).evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.byType(Dialog).last)).pop();
      await rig.beat();
    }
    Future<void> eachView(String scene) async {
      for (final dark in [false, true]) {
        for (final size in designBSizes) {
          await rig.show(size: size, dark: dark);
          await compare(
            '${scene}_${size.width.toInt()}_${dark ? 'dark' : 'light'}',
            pos,
          );
        }
      }
    }

    await eachView('empty');
    final cart = rig.container.read(cartControllerProvider.notifier);
    for (final (i, p) in const [
      ('قهوة تركية وسط', 3.5),
      ('كرواسون بالجبنة', 1.75),
      ('أرز بسمتي طويل الحبة 5 كغم', 9.25),
    ].indexed) {
      cart.addItem(
        ProductEntity(
          id: i + 1,
          name: p.$1,
          code: 'P-${1001 + i}',
          salePrice: p.$2,
          costPrice: 1,
          currentStock: 100,
          minStock: 0,
          trackInventory: false,
        ),
      );
    }
    await rig.beat();
    await eachView('cart');

    for (final dark in [false, true]) {
      await rig.show(size: designBSizes.first, dark: dark);
      for (final MapEntry(key: name, value: open) in _dialogs.entries) {
        // سياقُ حالة الشاشة نفسُه: منه تفتح شاشةُ البيع حواراتِها.
        final element = tester.element(pos);
        open(element, element as WidgetRef);
        await rig.beat(12);
        final surface = find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Material),
            )
            .first;
        if (surface.evaluate().isEmpty) {
          failures.add('$name: لم يُفتح الحوار');
          continue;
        }
        await compare('dialog_${name}_${dark ? 'dark' : 'light'}', surface);
        while (find.byType(Dialog).evaluate().isNotEmpty) {
          Navigator.of(tester.element(find.byType(Dialog).last)).pop();
          await rig.beat();
        }
      }
    }

    await rig.close();
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
