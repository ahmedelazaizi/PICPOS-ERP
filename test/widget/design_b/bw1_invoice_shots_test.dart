// B-W1 — لقطاتُ فاتورتَي المبيعات والمشتريات (قبل/بعد) عند 1366×768 و1100×700
// فاتح وداكن، وقياسُ الفيضان. الشاشةُ تُرسم داخل مساحة المحتوى (بعد القائمة
// الجانبيّة 200 وشريطَي التبويبات والمسار 63) لا على النافذة كاملةً.
//
//   $env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='bw1_after'
//   flutter test --no-pub test/widget/design_b/bw1_invoice_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

import '../../helpers/screenshot_fonts.dart';
import 'design_b_rig.dart' show designBSizes, designBSkip;

const _parties = [
  PicPosPartyOption(
    id: 7,
    name: 'سوبرماركت النخيل',
    meta: '0790000101',
    creditLimit: 500,
    balance: 180.25,
    paymentTermsDays: 30,
  ),
];

const _products = [
  PicPosProductOption(
    id: 1,
    name: 'أرز بسمتي 5 كغم',
    salePrice: 6.5,
    costPrice: 5,
    taxRate: 16,
    barcode: '101',
    unitName: 'قطعة',
  ),
  PicPosProductOption(
    id: 2,
    name: 'زيت دوار الشمس 1.8 لتر',
    salePrice: 3.25,
    costPrice: 2.5,
    taxRate: 16,
    barcode: '102',
    unitName: 'قطعة',
  ),
  PicPosProductOption(
    id: 3,
    name: 'معكرونة إيطالية طويلة 400 غم — كرتونة العرض الموسمي',
    salePrice: 0.75,
    costPrice: 0.5,
    taxRate: 16,
    barcode: '103',
    unitName: 'كرتونة',
  ),
];

Widget _form(PicPosInvoiceKind kind) => PicPosInvoiceForm(
  kind: kind,
  parties: _parties,
  products: _products,
  warehouses: const [
    PicPosWarehouseOption(
      id: 2,
      name: 'المستودع الرئيسي',
      branchName: 'الفرع الرئيسي',
    ),
  ],
  costCenters: const [PicPosNamedOption(id: 3, name: 'الإدارة')],
  systemTaxRate: 16,
  invoiceNumberPreview: 'يُولَّد تلقائياً',
  userName: 'مدير النظام',
  initialWarehouseId: 2,
  revenueAccounts: kind.isSales
      ? const [PicPosNamedOption(id: 41, name: '4121 — مبيعات محلية')]
      : const [],
  defaultRevenueAccountId: kind.isSales ? 41 : null,
  purchaseAccounts: kind.isSales
      ? const []
      : const [PicPosNamedOption(id: 51, name: '5111 — مشتريات محلية')],
  defaultPurchaseAccountId: kind.isSales ? null : 51,
  purchaseOrders: kind.isSales
      ? const []
      : [
          PicPosPurchaseOrderOption(
            id: 9,
            orderNumber: 'PO-0312',
            supplierId: 7,
            supplierName: 'مؤسسة البيادر',
            orderDate: DateTime(2026, 12, 1),
            total: 100,
          ),
        ],
  onPullPurchaseOrder: kind.isSales ? null : (_) async => const [],
  onCancel: () {},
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
      }) async {},
  onSaveDraft: kind.isSales
      ? ({
          required partyId,
          required notes,
          required items,
          required subtotal,
          required discount,
          required tax,
          required net,
        }) async {}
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
);

void main() {
  testWidgets('فاتورتا المبيعات والمشتريات: لقطات بلا فيضان', (tester) async {
    await loadScreenshotFonts();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    EditableText.debugDeterministicCursor = true;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tag = Platform.environment['PICPOS_SHOTS_TAG'] ?? 'bw1';
    final overflows = <String>[];
    final previous = FlutterError.onError;
    var shot = '';
    FlutterError.onError = (d) {
      final text = d.toString();
      if (text.contains('overflowed by')) {
        final amount = RegExp(r'overflowed by [^\n]*').firstMatch(text)![0]!;
        final where = RegExp(r'lib/[^\s)]+\.dart:\d+').firstMatch(text)?[0];
        overflows.add('$shot: $amount @ ${where ?? '?'}');
      } else {
        previous?.call(d);
      }
    };

    try {
      for (final size in designBSizes) {
        for (final dark in [false, true]) {
          for (final kind in PicPosInvoiceKind.values) {
            for (final filled in [false, true]) {
              shot =
                  '${kind.name}_${size.width.toInt()}_'
                  '${dark ? 'dark' : 'light'}_${filled ? 'lines' : 'empty'}';
              tester.view.physicalSize = size;
              final boundary = GlobalKey();
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pumpWidget(
                RepaintBoundary(
                  key: boundary,
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
                    home: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Scaffold(
                        body: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(width: 200),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: 63),
                                  Expanded(child: _form(kind)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              if (filled) {
                final party = find.byKey(
                  const Key('picpos_party_search_field'),
                );
                await tester.tap(party);
                await tester.enterText(party, 'سوبر');
                await tester.pumpAndSettle();
                await tester.tap(
                  find.byKey(const ValueKey('picpos_party_option_7')),
                );
                await tester.pumpAndSettle();
                for (final code in ['101', '102', '103']) {
                  await tester.enterText(find.byKey(quickAddSearchKey), code);
                  await tester.tap(find.text('إضافة'));
                  await tester.pumpAndSettle();
                }
              }
              final render =
                  boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              await tester.runAsync(() async {
                final image = await render.toImage();
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                File('build/design_b_shots/$tag/$shot.png')
                  ..parent.createSync(recursive: true)
                  ..writeAsBytesSync(bytes!.buffer.asUint8List());
              });
            }
          }
        }
      }
    } finally {
      FlutterError.onError = previous;
      debugDefaultTargetPlatformOverride = null;
      EditableText.debugDeterministicCursor = false;
    }
    debugPrint('OVERFLOWS(${overflows.length}):\n${overflows.join('\n')}');
    if (tag != 'bw1_before') expect(overflows, isEmpty);
  }, skip: designBSkip != null);
}
