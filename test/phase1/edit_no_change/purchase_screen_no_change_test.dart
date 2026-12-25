// الشاشةُ الحقيقيّة: قلمُ التعديل ← تأكيد ← نموذجُ «فاتورة مشتريات» ← حفظ، على
// قاعدةٍ حقيقيّة وبلا لمس أيّ حقل. فما يُحفَظ هنا هو ما تبنيه `_initialFromInvoice`
// و`_handleSavePurchaseSimple` لا نظيرُهما في عالَم الاختبار.
//
// اختبارٌ واحدٌ يمرّ على كلّ الفواتير: ثاني شاشةٍ كاملةٍ في الملفّ نفسِه تتعلّق
// (راجع `test/helpers/picpos_line_edit_driver.dart`).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/invoice_entity.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/models/purchase_doc.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';
import 'package:picpos_erp/presentation/purchases_picpos/screens/purchases_picpos_screen.dart';
import 'package:picpos_erp/presentation/screens/purchases/purchase_invoices_controller.dart';


import 'support/edit_scenarios.dart';
import 'support/edit_world.dart';

class _OneInvoice extends PurchaseInvoicesController {
  _OneInvoice(this._invoice);
  final InvoiceEntity _invoice;

  @override
  PurchaseInvoicesScreenState build() => PurchaseInvoicesScreenState(
        isLoading: false,
        allInvoices: [_invoice],
        filteredInvoices: [_invoice],
        filteredDocs: [PurchaseInvoiceDoc(_invoice)],
        postedInvoiceIds: {_invoice.id!},
      );
}

class _SignedIn extends AuthNotifier {
  _SignedIn(this._user);
  final User _user;

  @override
  AuthState build() => AuthState(
      isAuthenticated: true, userWithRole: UserWithRole(user: _user));
}

void main() {
  testWidgets('حفظُ الشاشة بلا لمس أيّ حقل لا يحرّك الدفاتر، والملاحظةُ وحدَها كذلك',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<T> real<T>(Future<T> Function() body) async =>
        (await tester.runAsync(body)) as T;
    Future<void> until(bool Function() done, String what) async {
      for (var i = 0; i < 300 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue, reason: 'لم يحدث: $what');
    }

    final w = await real(() => EditWorld.create(AppDatabase.forTesting()));
    final user = await real(() => (w.db.select(w.db.users)
          ..where((u) => u.id.equals(w.userId)))
        .getSingle());

    /// يفتح ويحفظ، ويتأكّد أنّ الرسالةَ [says] وأنّ السجلَّ زاد [logged].
    Future<void> openAndSave(int id,
        {String? note,
        ({int product, String typed})? price,
        required String says,
        required int logged}) async {
      final header = await real(() => w.db.getPurchaseInvoiceById(id));
      final edits = await real(
          () => w.count('activity_logs', "action = 'edit_purchase'"));
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(w.db),
          accountingServiceProvider.overrideWith(
              (ref) => w.container.read(accountingServiceProvider)),
          authProvider.overrideWith(() => _SignedIn(user)),
          currentUserPermissionsProvider
              .overrideWith((ref) async => const ['system_admin']),
          purchaseInvoicesControllerProvider.overrideWith(
              () => _OneInvoice(InvoiceEntity.fromPurchaseInvoice(header!))),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: PurchasesPicposScreen(),
          ),
        ),
      ));
      final pencil = find.byIcon(PhosphorIconsBold.pencilSimple);
      await until(() => pencil.evaluate().isNotEmpty, 'رسمُ الصفّ');
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      await tester.tap(pencil);
      final confirm = find.text('تعديل الفاتورة');
      await until(() => confirm.evaluate().isNotEmpty, 'حوارُ التأكيد');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(confirm);
      final form = find.byType(PicPosInvoiceForm);
      await until(() => form.evaluate().isNotEmpty, 'فتحُ النموذج');
      await tester.pump(const Duration(milliseconds: 400));
      if (note != null) {
        await tester.tap(find.byKey(const Key('picpos_invoice_notes_button')));
        await tester.pump(const Duration(milliseconds: 400));
        final dialog = find.byKey(const Key('picpos_invoice_notes_dialog'));
        await tester.enterText(
            find.descendant(of: dialog, matching: find.byType(TextField)),
            note);
        Navigator.of(tester.element(dialog)).pop();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }
      if (price != null) {
        // حرفاً ثمّ الباقي: نصٌّ يساوي المعروضَ دفعةً واحدةً لا يُعَدّ كتابة.
        final field = find.byKey(ValueKey('price_${price.product}'));
        await tester.enterText(field, '0');
        await tester.enterText(field, price.typed);
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('picpos_invoice_approve')));
      await until(() => form.evaluate().isEmpty, 'إغلاقُ النموذج بعد الحفظ');
      await tester.pump(const Duration(milliseconds: 400));
      // الرسالةُ تفرّق حفظاً بلا أثرٍ من حفظٍ مرفوض.
      expect(find.text(says), findsOneWidget);
      expect(
          await real(
              () => w.count('activity_logs', "action = 'edit_purchase'")),
          edits + logged,
          reason: 'سجلُّ النشاط');
      await tester.pump(const Duration(seconds: 6)); // رسالةُ النجاح
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }

    for (final (i, shape) in purchaseShapes.indexed) {
      final payment = payments[i];
      final id = await real(() async {
        final lines = [
          for (final l in shape.lines)
            PicPosInvoiceLine(
              productId: await w.product(tax: l.tax),
              productName: 'p',
              quantity: l.qty,
              unitPrice: l.cost,
              discount: l.discount,
              taxRate: l.tax,
              taxEnabled: l.tax > 0,
            ),
        ];
        final net = PicPosInvoiceTotals.from(lines,
                headerDiscount: shape.header, kind: PicPosInvoiceKind.purchase)
            .net;
        return w.buy(lines,
            headerDiscount: shape.header,
            method: payment.$1,
            paid: double.parse((net * payment.$2).toStringAsFixed(3)),
            notes: 'ملاحظة أولى');
      });
      final before = await real(w.books);
      final total = (await real(() => w.db.getPurchaseInvoiceById(id)))!
          .total
          .toStringAsFixed(3);
      await openAndSave(id,
          says: 'لا تغيير: الفاتورة كما هي بإجمالي $total', logged: 0);
      expect(await real(w.books), before, reason: '${shape.name} — $payment');
      if (i == 0) {
        await openAndSave(id,
            note: 'ملاحظة ثانية',
            says: 'حُفظت بيانات الفاتورة، ومبالغها كما هي بإجمالي $total',
            logged: 1);
        expect(await real(w.books), before, reason: 'الملاحظةُ وحدَها');
        expect((await real(() => w.db.getPurchaseInvoiceById(id)))!.notes,
            'ملاحظة ثانية');
      }
    }

    // سعرٌ أدقُّ من المعروض: الشاشةُ تعرض 0.012 و124.000، وكتابةُ 0.012 تعني 120.
    final product = await real(w.product);
    final fine = await real(() => w.buy([
          PicPosInvoiceLine(
              productId: product,
              productName: 'p',
              quantity: 10000,
              unitPrice: 0.0124),
        ]));
    await openAndSave(fine,
        says: 'لا تغيير: الفاتورة كما هي بإجمالي 124.000', logged: 0);
    await openAndSave(fine,
        price: (product: product, typed: '0.012'),
        says: 'تم الحفظ بنجاح',
        logged: 1);
    expect((await real(() => w.db.getPurchaseInvoiceById(fine)))!.total, 120);
    w.container.dispose();
  });
}
