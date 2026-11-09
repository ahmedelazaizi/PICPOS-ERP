// حارسٌ بنيويّ — كلُّ رمزٍ تعرضه مكتبةُ حقول المحرّر الجديد يصل الورقة.
//
// نظيرُ `designer_palette_is_renderable_test` (اللوحةُ القديمة تُقرأ مصدراً)
// لكنّه **يُشغّل** الحسابَ: يبني لكلّ مفتاحٍ في `editorFieldGroups` مستنداً
// ويمرّره بالخطّ الحقيقيّ (‏`buildValues` ← `paginate` ← `planPage`) على مستندٍ
// نموذجيٍّ كاملِ البيانات، ويشترط أن يبقى العنصرُ على الورقة.
//
// الفئةُ التي يحرسها: رمزٌ يُعرض في المحرّر ويُحفظ في القالب ثم يُسقطه الطبعُ
// بصمت لأنّ قيمتَه `''` (‏سبقه `page_number`، ثم `branch_name`).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/invoice_footer_setting.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_outline_panel.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

/// ما لا يمرّ بـ`resolveContentValue` عمداً:
///  - أشكالٌ ورموزٌ يرسمها الرسّام من نوع العنصر لا من قيمة نصّية؛
///  - `free_text` نصٌّ يكتبه المصمِّم؛
///  - `page_number` يضعه المحرّكُ لكلّ صفحة (‏`_placeBand`).
const _notValueDriven = <String>{
  'logo',
  'qr_code',
  'barcode',
  'line',
  'free_text',
  'page_number',
};

/// مستندٌ نموذجيّ لا ينقصه حقل — كلُّ ما يملؤه المنادون الحقيقيّون.
PrintPayload _fullPayload() => PrintPayload(
  invoiceNumber: 'INV-100',
  date: DateTime(2026, 11, 8, 14, 30),
  customerName: 'سارة',
  customerPhone: '0791234567',
  customerAddress: 'عمّان',
  customerTaxNumber: '310123456789',
  originalInvoiceNumber: 'INV-77',
  companyName: 'متجر',
  companyNameEn: 'Shop',
  companyCrNumber: '12345',
  companyAddress: 'عمّان',
  companyPhone: '065000000',
  companyTaxId: '987654',
  branchName: 'الفرع الرئيسي',
  paymentMethod: 'cash',
  cashierName: 'أحمد',
  saleType: 'default',
  notes: 'ملاحظة',
  salesInvoiceFooterNote: 'شكراً لزيارتكم',
  subtotal: 100,
  discount: 5,
  tax: 15.2,
  deliveryFee: 0,
  total: 110.2,
  paid: 120,
  remaining: 0,
  orderNumber: '5',
  cashAmount: 100,
  bankAmount: 20,
  clickAmount: 5,
  decimals: 3,
  taxBreakdown: const [
    TaxBreakdownLine(ratePercent: 16, taxable: 95, tax: 15.2),
  ],
  itemsCount: 4,
  totalQuantity: 6,
  hasLogo: true,
);

void main() {
  final keys = [
    for (final group in editorFieldGroups)
      for (final item in group.items) item.key,
  ];

  test('the palette is non-empty and has no duplicate key', () {
    expect(keys.length, greaterThan(30));
    expect(keys.toSet().length, keys.length, reason: 'مفتاحٌ مكرَّر في اللوحة');
  });

  test('the W5 tokens are all offered by the palette', () {
    expect(
      keys,
      containsAll(const [
        'amount_in_words',
        'customer_tax_number',
        'original_invoice_number',
        'taxable_amount',
        'tax_breakdown',
        'items_count',
        'total_quantity',
        'has_logo',
        'branch_name',
        'page_number',
      ]),
    );
  });

  test('every value-driven palette key survives layout on a full document', () {
    final dropped = <String>[];
    for (final key in keys.where((k) => !_notValueDriven.contains(k))) {
      final doc = TemplateDocument(
        paper: const PaperSpec(
          widthMm: 200,
          heightMm: 100,
          margins: MarginsMm.all(2),
        ),
        bands: [
          TemplateBand(
            id: BandId.info,
            heightMm: 10,
            elements: [
              TemplateElement(
                id: 'e',
                contentKey: key,
                xMm: 0,
                yMm: 0,
                wMm: 150,
                hMm: 10,
                labelAr: contentLabel(key).isEmpty ? null : contentLabel(key),
              ),
            ],
          ),
        ],
      );
      final values = TemplateRenderPipeline.buildValues(doc, _fullPayload());
      final ops = planPage(
        LayoutEngine.paginate(document: doc, rows: [], values: values).single,
      );
      final printed = ops.any((op) => op.text.trim().isNotEmpty);
      if ((values[key] ?? '').isEmpty || !printed) dropped.add(key);
    }
    expect(
      dropped,
      isEmpty,
      reason:
          'رموزٌ تُعرض في المحرّر وتُسقَط عند الطبع رغم اكتمال بيانات المستند. '
          'إمّا أن يُنفَّذ حلُّها في print_values أو تُرفع من اللوحة:\n  '
          '${dropped.join('\n  ')}',
    );
  });

  test('the footer-note token resolves through the real constant', () {
    expect(keys, contains(kSalesInvoiceFooterNoteToken));
  });

  test('sanity: a key with no resolver IS reported as dropped', () {
    // يثبت أنّ الحارس يرى الإسقاط فعلاً لا أنّه أخضرُ دائماً.
    const doc = TemplateDocument(
      paper: PaperSpec(widthMm: 200, heightMm: 100, margins: MarginsMm.all(2)),
      bands: [
        TemplateBand(
          id: BandId.info,
          heightMm: 10,
          elements: [
            TemplateElement(
              id: 'e',
              contentKey: 'no_such_token_xyz',
              xMm: 0,
              yMm: 0,
              wMm: 150,
              hMm: 10,
              labelAr: 'تسمية',
            ),
          ],
        ),
      ],
    );
    final values = TemplateRenderPipeline.buildValues(doc, _fullPayload());
    expect(values['no_such_token_xyz'], '');
  });
}
