// الشريط السفليّ الأفقيّ لفاتورة PicPos (المرحلة ٢) — الشكلُ والسلوك.
//
// المقيس (بخطّ Cairo الحقيقيّ):
//  • الإجماليّات والدفع والأزرار **كلُّها داخل الشريط** وضمن النافذة بلا تمرير،
//    والشريطُ لا يقتطع منطقةَ الجدول؛ ويلتفّ على العرض الضيّق وعند الخطّ ١٫٣.
//  • مبدّل «خصم على الفاتورة»: نسبة/قيمة — والمعروضُ هو المحفوظ.
//  • صندوقُ منع الائتمان: يظهر بالأرقام، يعطّل الاعتماد (والحفظ والطباعة)،
//    وزرُّ «تجاوز بإذن مدير» بالصلاحية وحدَها وبسببٍ إلزاميٍّ يُسلَّم للتسجيل.
//    الحدّ 0 = بلا حدّ، وسياسةُ «تحذير»/«إيقاف» لا تمنع.
//  • مركزُ الكلفة مقفولٌ للمبيعات حين يُمرَّر، حرٌّ للمشتريات.
//  • الترويسةُ صفّان متوازنان بلا فراغٍ في طرف الصفّ الثاني.
//  • أهدافُ الصفوف (±، حذف، الإدخال السريع) ≥ ٣٦ (٤٤ للمس).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';
import 'package:picpos_erp/services/credit_limit_guard.dart'
    show CreditLimitPolicy;

import '../helpers/real_cairo_font.dart';

const _barKey = Key('picpos_invoice_bottom_bar');
const _approve = Key('picpos_invoice_approve');
const _savePrint = Key('picpos_invoice_save_print');
const _draft = Key('picpos_invoice_save_draft');
const _preview = Key('picpos_invoice_preview_a4');

class _Rec {
  final saves = <Map<String, dynamic>>[];
  final overrides = <({int partyId, String reason, double exceededBy})>[];
  final order = <String>[];
  int drafts = 0;
}

PicPosProductOption _p(int id, double price) => PicPosProductOption(
      id: id,
      name: 'صنف $id',
      salePrice: price,
      costPrice: price, // الشراءُ يسعّر بالتكلفة: نفسُ المبلغ في النمطَين
      taxRate: 0,
      barcode: '${100 + id}',
    );

Future<_Rec> _pump(
  WidgetTester tester, {
  PicPosInvoiceKind kind = PicPosInvoiceKind.sales,
  double width = 1166,
  double height = 700,
  double textScale = 1.0,
  bool touch = false,
  List<PicPosPartyOption>? parties,
  CreditLimitPolicy policy = CreditLimitPolicy.block,
  bool canOverride = false,
  int? costCenterId,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final rec = _Rec();
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: Directionality(textDirection: TextDirection.rtl, child: child!),
    ),
    home: Scaffold(
      body: PicPosInvoiceForm(
        kind: kind,
        touchMode: touch,
        creditPolicy: policy,
        canOverrideCreditLimit: canOverride,
        initialCostCenterId: costCenterId,
        onCreditOverride: ({
          required partyId,
          required reason,
          required exceededBy,
        }) async {
          rec.order.add('override');
          rec.overrides
              .add((partyId: partyId, reason: reason, exceededBy: exceededBy));
        },
        parties: parties ??
            const [PicPosPartyOption(id: 7, name: 'شركة النور')],
        products: [_p(1, 50), _p(2, 30)],
        warehouses: const [
          PicPosWarehouseOption(
              id: 2, name: 'الرئيسي', branchName: 'الفرع الرئيسي'),
        ],
        costCenters: const [
          PicPosNamedOption(id: 3, name: 'الإدارة'),
          PicPosNamedOption(id: 4, name: 'المبيعات'),
        ],
        systemTaxRate: 0,
        invoiceNumberPreview: 'يُولَّد تلقائياً',
        userName: 'محمود',
        initialWarehouseId: 2,
        onCancel: () {},
        onSaveDraft: kind.isSales
            ? ({
                required partyId,
                required notes,
                required items,
                required subtotal,
                required discount,
                required tax,
                required net,
              }) async =>
                rec.drafts++
            : null,
        onPreviewA4: kind.isSales
            ? ({
                required partyId,
                required date,
                required items,
                required subtotal,
                required discount,
                required tax,
                required net,
                required paid,
                required notes,
              }) async {}
            : null,
        onSave: ({
          required partyId,
          required supplierInvoiceNumber,
          required date,
          required subtotal,
          required discount,
          required tax,
          required net,
          required paid,
          required notes,
          required items,
          required warehouseId,
          required costCenterId,
          required paymentMethod,
          required printAfterSave,
          required sourceOrderId,
        }) async {
          rec.order.add('save');
          rec.saves.add({
            'partyId': partyId,
            'subtotal': subtotal,
            'discount': discount,
            'net': net,
            'paid': paid,
            'costCenterId': costCenterId,
            'method': paymentMethod,
          });
        },
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return rec;
}

Future<void> _addItem(WidgetTester tester, int id) async {
  // على العرض الضيّق مع خطٍّ كبير تتمرّر الصفحةُ إلى سطر الإدخال السريع.
  await tester.ensureVisible(find.byKey(quickAddSearchKey));
  await tester.enterText(find.byKey(quickAddSearchKey), '${100 + id}');
  await tester.ensureVisible(find.text('إضافة'));
  await tester.tap(find.text('إضافة'));
  await tester.pumpAndSettle();
}

Future<void> _pickParty(WidgetTester tester, String name,
    {bool purchase = false}) async {
  await tester.tap(find.text(purchase ? 'اختر المورد' : 'اختر العميل'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

/// يلتقط أخطاءَ الفيض فقط ويعيد المعالجَ الأصليَّ دائماً (وإلّا علِق المُشغِّل).
Future<void> _capture(List<String> over, Future<void> Function() body) async {
  final prev = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.toString().contains('overflowed')) {
      over.add(d.toString().split('\n').take(3).join(' | '));
    } else {
      prev?.call(d);
    }
  };
  try {
    await body();
  } finally {
    FlutterError.onError = prev;
  }
}

Rect _rect(WidgetTester tester, Finder f) => tester.getRect(f);

bool _enabled(WidgetTester tester, Key k) {
  final w = tester.widget(find.byKey(k));
  if (w is FilledButton) return w.onPressed != null;
  if (w is OutlinedButton) return w.onPressed != null;
  throw StateError('not a button: $w');
}

const _limited = PicPosPartyOption(
  id: 7,
  name: 'شركة النور',
  creditLimit: 100,
  balance: 80,
);

void main() {
  setUpAll(loadRealCairoFont);

  group('الشريط السفليّ: الإجماليّات والدفع ظاهرةٌ بلا تمرير', () {
    testWidgets('كلُّ العناصر داخل الشريط وضمن النافذة، والجدولُ لا يُقتطَع',
        (tester) async {
      await _pump(tester);
      await _pickParty(tester, 'شركة النور');
      await _addItem(tester, 1);
      await _addItem(tester, 2);

      final bar = _rect(tester, find.byKey(_barKey));
      final view = tester.view.physicalSize;
      expect(bar.bottom, lessThanOrEqualTo(view.height + .5),
          reason: 'الشريطُ تحت حافّة النافذة');
      for (final k in const [
        'picpos_invoice_grand_total',
        'picpos_invoice_discount_field',
        'picpos_paid_field',
        'picpos_remaining',
        'picpos_invoice_approve',
        'picpos_invoice_save_print',
        'picpos_invoice_notes_button',
        'picpos_invoice_back',
        'picpos_invoice_save_draft',
        'picpos_invoice_preview_a4',
      ]) {
        final r = _rect(tester, find.byKey(Key(k)));
        expect(bar.contains(r.center), isTrue, reason: '$k خارج الشريط');
      }
      for (final t in const [
        'المجموع الفرعي',
        'إجمالي الخصم',
        'الصافي',
        'تاريخ الاستحقاق',
        'خصم على الفاتورة',
        'نقدي',
        'آجل',
        'تحويل',
        'المتبقي',
      ]) {
        // داخل الشريط نفسِه لا في تذييل الجدول (الذي يكرّر المجموع).
        expect(find.descendant(of: find.byKey(_barKey), matching: find.text(t)),
            findsWidgets,
            reason: '«$t» ليس في الشريط');
      }
      // منطقةُ التمرير (الجدول) تنتهي عند أعلى الشريط وفيها ارتفاعٌ معقول.
      final scroll = _rect(tester, find.byKey(const Key('picpos_invoice_scroll')));
      expect(scroll.bottom, lessThanOrEqualTo(bar.top + .5));
      expect(scroll.height, greaterThan(250),
          reason: 'الشريطُ ابتلع منطقةَ الجدول');
    });

    testWidgets('الأزرار الخمسة والعناوين: اعتماد F9 + حفظ وطباعة + معاينة بلا حفظ',
        (tester) async {
      await _pump(tester);
      expect(find.text('مراجعة واعتماد'), findsOneWidget);
      expect(find.text('F9'), findsOneWidget);
      expect(find.text('حفظ وطباعة'), findsOneWidget);
      expect(find.text('معاينة A4 (بلا حفظ)'), findsOneWidget);
      expect(find.text('ملاحظات'), findsOneWidget);
      expect(find.text('رجوع'), findsOneWidget);
      // الاعتمادُ بلون الهويّة (أزرق في PicPos).
      final bg = tester.widget<FilledButton>(find.byKey(_approve)).style!.backgroundColor!.resolve({});
      expect(bg, AppColors.primary);
      if (Brand.isPicPos) {
        expect(bg!.b, greaterThan(bg.r), reason: 'ليس أزرق');
      }
    });

    testWidgets('عرضٌ ضيّق (حاوية ٨٢٤): الشريط يلتفّ إلى أسطرٍ بلا فيض',
        (tester) async {
      final over = <String>[];
      await _capture(over, () async {
      await _pump(tester, width: 824, height: 700);
      await _pickParty(tester, 'شركة النور');
      await _addItem(tester, 1);
      });
      final approveTop = tester.getTopLeft(find.byKey(_approve)).dy;
      final backTop = tester.getTopLeft(find.byKey(const Key('picpos_invoice_back'))).dy;
      expect(backTop, greaterThan(approveTop + 20),
          reason: 'لم يلتفّ: «رجوع» على سطر الاعتماد نفسِه');
      final bar = _rect(tester, find.byKey(_barKey));
      expect(bar.bottom, lessThanOrEqualTo(700.5));
      expect(bar.width, closeTo(824, 1));
      expect(over, isEmpty, reason: over.join('\n'));
    });

    for (final w in const [1166.0, 824.0]) {
      testWidgets('مقياس الخطّ ١٫٣ على حاوية ${w.toInt()}: بلا فيضٍ والشريطُ لا يتجاوز نصفَ الارتفاع',
          (tester) async {
        final over = <String>[];
        await _capture(over, () async {
          await _pump(tester, width: w, height: 700, textScale: 1.3);
          await _pickParty(tester, 'شركة النور');
          await _addItem(tester, 1);
          await _addItem(tester, 2);
        });
        final bar = _rect(tester, find.byKey(_barKey));
        expect(bar.height, lessThanOrEqualTo(350 + .5),
            reason: 'الشريطُ تجاوز نصفَ الارتفاع');
        expect(bar.bottom, lessThanOrEqualTo(700.5));
        expect(over, isEmpty, reason: over.join('\n'));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('العميلُ النقديّ: لا حقلَ مدفوع ولا متبقّي (يُسدَّد كاملاً)',
        (tester) async {
      await _pump(tester, parties: const [
        PicPosPartyOption(id: 1, name: 'عميل نقدي', isCashParty: true),
      ]);
      await _pickParty(tester, 'عميل نقدي');
      await _addItem(tester, 1);
      expect(find.byKey(const Key('picpos_paid_field')), findsNothing);
      expect(find.byKey(const Key('picpos_remaining')), findsNothing);
    });
  });

  group('مبدّل خصم الفاتورة: نسبة / قيمة', () {
    testWidgets('% يحسب من الإجماليّ والمعروضُ هو المحفوظ', (tester) async {
      final rec = await _pump(tester);
      await _pickParty(tester, 'شركة النور');
      await _addItem(tester, 1); // ٥٠
      await _addItem(tester, 2); // ٣٠ ⇒ ٨٠
      await tester.tap(find.byKey(const Key('picpos_discount_mode_pct')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('picpos_invoice_discount_field')), '10');
      await tester.pumpAndSettle();
      // ١٠٪ من ٨٠ = ٨ ⇒ الصافي ٧٢.
      expect(find.text('8.000'), findsWidgets);
      expect(find.textContaining('72.000'), findsWidgets);
      await tester.tap(find.byKey(_approve));
      await tester.pumpAndSettle();
      // «نقدي» لعميلٍ مسجَّل بالصافي كاملاً: لا حوارَ تأكيد.
      expect(rec.saves.single['discount'], 8.0);
      expect(rec.saves.single['net'], 72.0);
      expect(rec.saves.single['subtotal'], 80.0);
    });

    testWidgets('التبديل إلى «قيمة» يحوّل ما في الحقل ويُبقي الخصمَ نفسَه',
        (tester) async {
      final rec = await _pump(tester);
      await _pickParty(tester, 'شركة النور');
      await _addItem(tester, 1);
      await _addItem(tester, 2);
      const field = Key('picpos_invoice_discount_field');
      await tester.tap(find.byKey(const Key('picpos_discount_mode_pct')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(field), '25'); // ٢٥٪ من ٨٠ = ٢٠
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picpos_discount_mode_val')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(field)).controller!.text,
          '20.000');
      expect(find.textContaining('60.000'), findsWidgets);
      await tester.enterText(find.byKey(field), '5');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_approve));
      await tester.pumpAndSettle();
      expect(rec.saves.single['discount'], 5.0);
      expect(rec.saves.single['net'], 75.0);
    });

    testWidgets('نسبةٌ فوق ١٠٠ تُقصّ عند الإجماليّ ولا تنتج صافياً سالباً',
        (tester) async {
      await _pump(tester);
      await _pickParty(tester, 'شركة النور');
      await _addItem(tester, 1);
      await tester.tap(find.byKey(const Key('picpos_discount_mode_pct')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('picpos_invoice_discount_field')), '250');
      await tester.pumpAndSettle();
      // الصافي في الشريط صفرٌ لا سالب (الخصمُ مقصوصٌ عند الإجماليّ).
      final net = tester
          .widgetList<Text>(find.descendant(
              of: find.byKey(const Key('picpos_invoice_grand_total')),
              matching: find.byType(Text)))
          .map((t) => t.data!)
          .join(' ');
      expect(net, contains('0.000'));
      expect(net, isNot(contains('-')), reason: 'صافٍ سالب');
    });
  });

  group('صندوق منع الحفظ عند تجاوز الحدّ الائتماني', () {
    Future<_Rec> exceeded(WidgetTester tester,
        {bool canOverride = false,
        CreditLimitPolicy policy = CreditLimitPolicy.block,
        PicPosPartyOption party = _limited}) async {
      final rec = await _pump(tester,
          parties: [party], canOverride: canOverride, policy: policy);
      await _pickParty(tester, party.name);
      await _addItem(tester, 1); // ٥٠
      await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
      await tester.pumpAndSettle(); // آجل ⇒ المدفوع ٠ ⇒ تعرّض ٨٠+٥٠ فوق الحد ١٠٠
      return rec;
    }

    testWidgets('يظهر بالأرقام ويعطّل الاعتماد والحفظ والطباعة وتبقى المسودة والمعاينة',
        (tester) async {
      final rec = await exceeded(tester);
      expect(find.byKey(const Key('picpos_credit_block_box')), findsOneWidget);
      final figures = tester
          .widget<Text>(find.byKey(const Key('picpos_credit_block_figures')))
          .data!;
      expect(figures, contains('80.000'), reason: 'المتبقي على الحساب');
      expect(figures, contains('20.000'), reason: 'المتاح');
      expect(figures, contains('30.000'), reason: 'المتجاوَز');
      expect(figures, contains('100.000'), reason: 'الحد');
      expect(
          tester
              .widget<Text>(find.byKey(const Key('picpos_credit_block_need')))
              .data!,
          contains('30.000'),
          reason: 'ما يلزم دفعه');
      expect(_enabled(tester, _approve), isFalse);
      expect(_enabled(tester, _savePrint), isFalse);
      expect(_enabled(tester, _draft), isTrue);
      expect(_enabled(tester, _preview), isTrue);
      // F9 لا يتجاوز التعطيل.
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pumpAndSettle();
      expect(rec.saves, isEmpty);
    });

    testWidgets('زرُّ «تجاوز بإذن مدير» بالصلاحية وحدَها', (tester) async {
      await exceeded(tester);
      expect(find.byKey(const Key('picpos_credit_override_button')),
          findsNothing);
      expect(find.byKey(const Key('picpos_credit_no_override_note')),
          findsOneWidget);
    });

    testWidgets('التجاوز يتطلّب سبباً ويُسلَّم للتسجيل قبل الحفظ', (tester) async {
      final rec = await exceeded(tester, canOverride: true);
      expect(find.byKey(const Key('picpos_credit_override_button')),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('picpos_credit_override_button')));
      await tester.pumpAndSettle();
      // بلا سببٍ: التأكيدُ معطَّل.
      var confirm = tester.widget<FilledButton>(
          find.byKey(const Key('picpos_credit_override_confirm')));
      expect(confirm.onPressed, isNull);
      await tester.enterText(
          find.byKey(const Key('picpos_credit_override_reason')), '   ');
      await tester.pump();
      confirm = tester.widget<FilledButton>(
          find.byKey(const Key('picpos_credit_override_confirm')));
      expect(confirm.onPressed, isNull, reason: 'سببٌ من فراغات');
      await tester.enterText(
          find.byKey(const Key('picpos_credit_override_reason')),
          'عميلٌ استراتيجيّ — موافقة المدير');
      await tester.pump();
      await tester.tap(find.byKey(const Key('picpos_credit_override_confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_credit_override_box')),
          findsOneWidget);
      expect(find.byKey(const Key('picpos_credit_block_box')), findsNothing);
      expect(_enabled(tester, _approve), isTrue);
      expect(rec.saves, isEmpty, reason: 'التجاوزُ وحدَه لا يحفظ');

      await tester.tap(find.byKey(_approve));
      await tester.pumpAndSettle();
      expect(rec.order, ['override', 'save'],
          reason: 'السببُ يُسجَّل قبل الحفظ مباشرةً');
      expect(rec.overrides.single.reason, 'عميلٌ استراتيجيّ — موافقة المدير');
      expect(rec.overrides.single.partyId, 7);
      expect(rec.overrides.single.exceededBy, 30.0);
    });

    testWidgets('إلغاءُ حوار التجاوز لا يرفع المنع', (tester) async {
      await exceeded(tester, canOverride: true);
      await tester.tap(find.byKey(const Key('picpos_credit_override_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_credit_block_box')), findsOneWidget);
      expect(_enabled(tester, _approve), isFalse);
    });

    testWidgets('دفعُ المقدار المطلوب يرفع المنعَ تلقائياً', (tester) async {
      final rec = await exceeded(tester);
      await tester.enterText(find.byKey(const Key('picpos_paid_field')), '30');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_credit_block_box')), findsNothing);
      expect(_enabled(tester, _approve), isTrue);
      await tester.tap(find.byKey(_approve));
      await tester.pumpAndSettle();
      // (آجل: لا حوارَ تأكيدٍ لدفعٍ جزئيّ)
      expect(rec.saves.single['paid'], 30.0);
    });

    testWidgets('الحدّ ٠ = بلا حدّ: لا صندوقَ ولا تعطيل', (tester) async {
      await exceeded(tester,
          party: const PicPosPartyOption(
              id: 7, name: 'شركة النور', creditLimit: 0, balance: 5000));
      expect(find.byKey(const Key('picpos_credit_block_box')), findsNothing);
      expect(_enabled(tester, _approve), isTrue);
    });

    testWidgets('سياسةُ «تحذير»: تنبيهٌ كهرمانيّ بلا تعطيل', (tester) async {
      await exceeded(tester, policy: CreditLimitPolicy.warn);
      expect(find.byKey(const Key('picpos_credit_warn_box')), findsOneWidget);
      expect(find.byKey(const Key('picpos_credit_block_box')), findsNothing);
      expect(_enabled(tester, _approve), isTrue);
    });

    testWidgets('سياسةُ «إيقاف»: لا شيء', (tester) async {
      await exceeded(tester, policy: CreditLimitPolicy.off);
      expect(find.byKey(const Key('picpos_credit_block_box')), findsNothing);
      expect(find.byKey(const Key('picpos_credit_warn_box')), findsNothing);
      expect(_enabled(tester, _approve), isTrue);
    });

    testWidgets('داخل الحدّ: لا صندوق', (tester) async {
      await exceeded(tester,
          party: const PicPosPartyOption(
              id: 7, name: 'شركة النور', creditLimit: 1000, balance: 80));
      expect(find.byKey(const Key('picpos_credit_block_box')), findsNothing);
    });

    testWidgets('على المشتريات: المورّدُ يُحجَب بسياسته نفسِها', (tester) async {
      await _pump(tester,
          kind: PicPosInvoiceKind.purchase, parties: const [_limited]);
      await _pickParty(tester, 'شركة النور', purchase: true);
      await _addItem(tester, 1);
      await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_credit_block_box')), findsOneWidget);
      expect(_enabled(tester, _approve), isFalse);
    });

    testWidgets('الصندوق بخطّ ١٫٣ على ٨٢٤: بلا فيضٍ والشريطُ ضمن النافذة',
        (tester) async {
      final over = <String>[];
      await _capture(over, () async {
        await _pump(tester,
            width: 824, textScale: 1.3, parties: const [_limited]);
        await _pickParty(tester, 'شركة النور');
        await _addItem(tester, 1);
        await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
        await tester.pumpAndSettle();
      });
      expect(find.byKey(const Key('picpos_credit_block_box')), findsOneWidget);
      expect(_rect(tester, find.byKey(_barKey)).bottom, lessThanOrEqualTo(700.5));
      expect(over, isEmpty, reason: over.join('\n'));
    });
  });

  group('مركزُ الكلفة', () {
    Finder lockIcon() => find.descendant(
          of: find.byWidgetPredicate((w) =>
              w is Text && w.data == 'مركز التكلفة'),
          matching: find.byType(Icon),
        );

    testWidgets('مقفولٌ للمبيعات حين يُمرَّر: لا منتقي ويُحفَظ كما مُرِّر',
        (tester) async {
      final rec = await _pump(tester, costCenterId: 3);
      expect(find.text('الإدارة'), findsOneWidget);
      // نقرةٌ على القيمة لا تفتح منتقياً.
      await tester.tap(find.text('الإدارة'));
      await tester.pumpAndSettle();
      expect(find.text('اختر مركز التكلفة'), findsNothing,
          reason: 'منتقٍ لحقلٍ مقفول');
      expect(find.byIcon(PhosphorIconsBold.lockSimple), findsWidgets);
      await _pickParty(tester, 'شركة النور');
      await _addItem(tester, 1);
      await tester.tap(find.byKey(_approve));
      await tester.pumpAndSettle();
      expect(rec.saves.single['costCenterId'], 3);
      expect(lockIcon, isNotNull);
    });

    testWidgets('حرٌّ للمبيعات حين لا يُمرَّر', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('بلا'));
      await tester.pumpAndSettle();
      expect(find.text('اختر مركز التكلفة'), findsOneWidget);
    });

    testWidgets('حرٌّ للمشتريات حتى لو مُرِّر', (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.purchase, costCenterId: 3);
      await tester.tap(find.text('الإدارة'));
      await tester.pumpAndSettle();
      expect(find.text('اختر مركز التكلفة'), findsOneWidget,
          reason: 'القفلُ للمبيعات وحدَها');
    });
  });

  group('الترويسة: صفّان متوازنان', () {
    testWidgets('كلُّ صفٍّ يملأ العرضَ نفسَه بلا فراغٍ في الطرف', (tester) async {
      await _pump(tester, width: 1166);
      final two = find.byKey(const Key('picpos_invoice_header_two_rows'));
      expect(two, findsOneWidget);
      final cells = find.descendant(
        of: two,
        matching: find.byWidgetPredicate((w) =>
            w is SizedBox && w.height != null && w.height! >= 70 && w.height! <= 100),
      );
      final rects = [
        for (var i = 0; i < cells.evaluate().length; i++)
          tester.getRect(cells.at(i))
      ];
      final rows = <double, List<Rect>>{};
      for (final r in rects) {
        rows.putIfAbsent(r.top.roundToDouble(), () => []).add(r);
      }
      expect(rows.length, 2, reason: 'ليست صفّين');
      final spans = [
        for (final row in rows.values)
          (row.map((r) => r.left).reduce((a, b) => a < b ? a : b),
              row.map((r) => r.right).reduce((a, b) => a > b ? a : b))
      ];
      expect(spans[0].$1, closeTo(spans[1].$1, 1.5));
      expect(spans[0].$2, closeTo(spans[1].$2, 1.5),
          reason: 'فراغٌ في طرف أحد الصفّين');
      // الدفعُ والاستحقاقُ ليسا في الترويسة.
      final header = _rect(tester, find.byKey(const Key('picpos_invoice_header_card')));
      for (final t in const ['تاريخ الاستحقاق', 'خصم على الفاتورة']) {
        expect(header.contains(_rect(tester, find.text(t)).center), isFalse,
            reason: '«$t» في الترويسة لا الشريط');
      }
      expect(
          find.descendant(
              of: find.byKey(const Key('picpos_invoice_header_card')),
              matching: find.text('الضريبة')),
          findsOneWidget);
    });
  });

  group('كثافة: أهدافُ الصفوف ≥ ٣٦ (٤٤ للمس)', () {
    for (final touch in [false, true]) {
      testWidgets('${touch ? 'لمس ٤٤' : 'مكتبيّ ٣٦'}: ± وحذف والإدخال السريع',
          (tester) async {
        await _pump(tester, touch: touch);
        await _addItem(tester, 1);
        final want = touch ? 44.0 : 36.0;
        // الحذف: حاويةُ الأيقونة.
        final del = tester.getSize(find
            .ancestor(
                of: find.byIcon(PhosphorIconsBold.trash),
                matching: find.byType(Container))
            .first);
        expect(del.height, greaterThanOrEqualTo(want - .01), reason: 'حذف');
        expect(del.width, greaterThanOrEqualTo(want - .01), reason: 'حذف');
        for (final ic in [PhosphorIconsBold.plus, PhosphorIconsBold.minus]) {
          final step = tester.getSize(find
              .ancestor(of: find.byIcon(ic), matching: find.byType(InkWell))
              .first);
          expect(step.height, greaterThanOrEqualTo(want - .01), reason: '$ic');
        }
        // الإدخال السريع: زرُّ «إضافة» وحقلُ البحث.
        final add = tester.getSize(find
            .ancestor(of: find.text('إضافة'), matching: find.byType(InkWell))
            .first);
        expect(add.height, greaterThanOrEqualTo(want - .01), reason: 'إضافة');
        final search = tester.getSize(find
            .ancestor(
                of: find.byKey(quickAddSearchKey),
                matching: find.byType(Container))
            .first);
        expect(search.height, greaterThanOrEqualTo(want - .01),
            reason: 'بحث الإدخال السريع');
        // أزرارُ الشريط.
        for (final k in [_approve, _savePrint]) {
          expect(tester.getSize(find.byKey(k)).height,
              greaterThanOrEqualTo(want - .01),
              reason: '$k');
        }
      });
    }
  });
}
