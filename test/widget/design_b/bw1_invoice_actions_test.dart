// B-W1 — ترتيبُ B4 لفاتورتَي المبيعات والمشتريات: المناطقُ في مواضعها عند
// 1366×768 و1100×700، وكلُّ فعلٍ واختصارٍ يصل معالجَه نفسَه من موضعه الجديد.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

const _parties = [PicPosPartyOption(id: 7, name: 'شركة النور')];

final _products = [
  for (var i = 1; i <= 8; i++)
    PicPosProductOption(
      id: i,
      name: 'صنف رقم $i',
      salePrice: 10,
      costPrice: 6,
      taxRate: 16,
      barcode: '10$i',
    ),
];

class _Calls {
  final saves = <bool>[];
  int drafts = 0;
  int previews = 0;
  int cancels = 0;
}

Future<_Calls> _pump(
  WidgetTester tester, {
  required PicPosInvoiceKind kind,
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final calls = _Calls();
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: PicPosInvoiceForm(
            kind: kind,
            parties: _parties,
            products: _products,
            warehouses: const [
              PicPosWarehouseOption(
                id: 2,
                name: 'الرئيسي',
                branchName: 'الفرع الرئيسي',
              ),
            ],
            costCenters: const [PicPosNamedOption(id: 3, name: 'الإدارة')],
            systemTaxRate: 16,
            invoiceNumberPreview: 'INV-1',
            userName: 'محمود',
            initialWarehouseId: 2,
            onCancel: () => calls.cancels++,
            onSave:
                ({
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
                }) async => calls.saves.add(printAfterSave),
            onSaveDraft: kind.isSales
                ? ({
                    required partyId,
                    required notes,
                    required items,
                    required subtotal,
                    required discount,
                    required tax,
                    required net,
                  }) async => calls.drafts++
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
                  }) async => calls.previews++
                : null,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return calls;
}

Finder _key(String k) => find.byKey(Key(k));

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _chooseParty(WidgetTester tester) async {
  final field = _key('picpos_party_search_field');
  await tester.tap(field);
  await tester.enterText(field, 'شركة');
  await tester.pumpAndSettle();
  await _tap(tester, find.byKey(const ValueKey('picpos_party_option_7')));
}

Future<void> _add(WidgetTester tester, int i) async {
  await tester.enterText(find.byKey(quickAddSearchKey), '10$i');
  await _tap(tester, find.text('إضافة'));
}

void main() {
  for (final kind in PicPosInvoiceKind.values) {
    for (final size in const [Size(1166, 705), Size(900, 637)]) {
      testWidgets('${kind.name} ${size.width.toInt()}: المناطقُ والأفعال', (
        tester,
      ) async {
        final calls = await _pump(tester, kind: kind, size: size);
        final header = tester.getRect(_key('picpos_invoice_page_header'));
        final side = tester.getRect(_key('picpos_invoice_header_card'));
        final main = tester.getRect(_key('picpos_invoice_scroll'));
        final bar = tester.getRect(_key('picpos_invoice_bottom_bar'));

        // المناطق: ترويسة ٤٨ ← عمودُ المستند يمينَ البنود ← شريطٌ بعرض الصفحة.
        expect(header.height, 48);
        expect(side.width, size.width < 1000 ? 232 : 276);
        expect(side.left, greaterThan(main.right));
        expect(bar.width, size.width);
        expect(bar.bottom, size.height);
        expect(side.bottom, lessThanOrEqualTo(bar.top));
        for (final k in ['back', 'notes_button']) {
          expect(
            header.contains(tester.getCenter(_key('picpos_invoice_$k'))),
            isTrue,
            reason: k,
          );
        }
        for (final k in ['approve', 'save_print', 'grand_total']) {
          expect(
            bar.contains(tester.getCenter(_key('picpos_invoice_$k'))),
            isTrue,
            reason: k,
          );
        }

        // F2 يعيد التركيزَ إلى سطر الإضافة.
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<EditableText>(
                find.descendant(
                  of: find.byKey(quickAddSearchKey),
                  matching: find.byType(EditableText),
                ),
              )
              .focusNode
              .hasFocus,
          isTrue,
        );

        await _chooseParty(tester);
        for (var i = 1; i <= 8; i++) {
          await _add(tester, i);
        }
        // سبعةُ أسطرٍ على الأقلّ تظهر في 1366×768 (قبولُ الدفعة 1-أ).
        if (size.width > 1000) {
          final list = tester.getRect(_key('picpos_lines_list'));
          final rows = [
            for (var i = 1; i <= 8; i++)
              if (_key('picpos_line_row_$i').evaluate().isNotEmpty)
                tester.getRect(_key('picpos_line_row_$i')),
          ];
          expect(
            rows.where((r) => r.top >= list.top - 1 && r.bottom <= list.bottom + 1),
            hasLength(greaterThanOrEqualTo(7)),
          );
        }

        // الملاحظاتُ ورقةٌ جانبيّة، وما يُكتب فيها يبقى.
        await _tap(tester, _key('picpos_invoice_notes_button'));
        final sheet = _key('picpos_invoice_notes_dialog');
        await tester.enterText(
          find.descendant(of: sheet, matching: find.byType(TextField)),
          'ملاحظة',
        );
        await _tap(tester, find.text('تم'));
        expect(sheet, findsNothing);
        expect(find.text('ملاحظات •'), findsOneWidget);

        // المنتقي المشترك يختار المخزنَ ومركزَ التكلفة.
        await _tap(tester, find.text('بلا').first);
        await _tap(tester, find.text('الإدارة'));
        expect(find.text('الإدارة'), findsOneWidget);

        // آجل: لا مدفوع، فيُحفظ بلا حوار تأكيد.
        await _tap(tester, find.byKey(const ValueKey('picpos_method_credit')));
        await _tap(tester, _key('picpos_invoice_approve'));
        expect(calls.saves, [false], reason: 'زرُّ الاعتماد');
        // النقرُ خارج الحقول لا يُسقط F9.
        await tester.sendKeyEvent(LogicalKeyboardKey.f9);
        await tester.pumpAndSettle();
        expect(calls.saves, [false, false], reason: 'F9');
        await _tap(tester, _key('picpos_invoice_save_print'));
        expect(calls.saves, [false, false, true]);

        if (kind.isSales) {
          await _tap(tester, _key('picpos_invoice_save_draft'));
          await _tap(tester, _key('picpos_invoice_preview_a4'));
          expect(calls.drafts, 1);
          expect(calls.previews, 1);
        } else {
          expect(_key('picpos_invoice_save_draft'), findsNothing);
          expect(_key('picpos_invoice_preview_a4'), findsNothing);
        }

        // رجوع / Esc: يسأل قبل فقد البنود.
        await _tap(tester, _key('picpos_invoice_back'));
        await _tap(tester, _key('picpos_invoice_discard_stay'));
        expect(calls.cancels, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await _tap(tester, _key('picpos_invoice_discard_confirm'));
        expect(calls.cancels, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
