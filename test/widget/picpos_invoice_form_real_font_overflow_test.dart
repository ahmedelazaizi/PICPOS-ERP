// DEFECT-049 — purchase/sales invoice form header cells, party block and the
// payment card overflowed by 2/7/8px on the real Windows app (Cairo font).
// Measured with the REAL Cairo font (the default Ahem test font hides it),
// RTL/LTR x light/dark at 1366x768, 1600x900 and 1920x1080.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

import '../helpers/real_cairo_font.dart';
const _parties = [PicPosPartyOption(id: 7, name: 'شركة النور')];
const _products = [
  PicPosProductOption(
    id: 1,
    name: 'ورق طباعة A4',
    salePrice: 60,
    costPrice: 40,
    taxRate: 14,
    barcode: '6221',
  ),
];
const _warehouses = [
  PicPosWarehouseOption(id: 2, name: 'الرئيسي', branchName: 'الفرع الرئيسي'),
];
const _revenue = [
  PicPosNamedOption(id: 41, name: '4121 — مبيعات محلية'),
  PicPosNamedOption(id: 42, name: '4122 — مبيعات تصدير'),
];

class _Calls {
  final saves = <bool>[];
  int drafts = 0;
  int previews = 0;
  int cancels = 0;
  final revenue = <int?>[];
}

Future<_Calls> _pump(
  WidgetTester tester, {
  required PicPosInvoiceKind kind,
  required Size size,
  TextDirection dir = TextDirection.rtl,
  Brightness brightness = Brightness.light,
  List<String>? overflows,
  PicPosInvoiceInitial? initial,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);

  final calls = _Calls();
  final previous = FlutterError.onError;
  if (overflows != null) {
    FlutterError.onError = (d) {
      final s = d.toString();
      if (s.contains('overflowed')) {
        overflows.add(s
            .split('\n')
            .where((l) => l.contains('overflowed by') || l.contains('.dart:'))
            .take(3)
            .join(' | '));
      }
    };
  }
  try {
    await tester.pumpWidget(MaterialApp(
      theme: PicPosTheme.lightTheme,
      darkTheme: PicPosTheme.darkTheme,
      themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) =>
          Directionality(textDirection: dir, child: child!),
      home: Scaffold(
        body: PicPosInvoiceForm(
          kind: kind,
          parties: _parties,
          products: _products,
          warehouses: _warehouses,
          costCenters: const [PicPosNamedOption(id: 3, name: 'الإدارة')],
          systemTaxRate: 14,
          invoiceNumberPreview: 'INV-1042',
          userName: 'محمود',
          initialWarehouseId: 2,
          initial: initial,
          revenueAccounts: kind.isSales ? _revenue : const [],
          defaultRevenueAccountId: kind.isSales ? 41 : null,
          onRevenueAccountChanged: calls.revenue.add,
          onCancel: () => calls.cancels++,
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
          }) async =>
              calls.saves.add(printAfterSave),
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
                  calls.drafts++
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
                }) async =>
                  calls.previews++
              : null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  } finally {
    if (overflows != null) FlutterError.onError = previous;
  }
  return calls;
}


void main() {
  setUpAll(loadRealCairoFont);
  // The real app runs on Windows (desktop density / TextField metrics).
  const sizes = [Size(1366, 768), Size(1600, 900), Size(1920, 1080)];
  for (final kind in PicPosInvoiceKind.values) {
    for (final size in sizes) {
      for (final dir in TextDirection.values) {
        for (final b in Brightness.values) {
          testWidgets(
              '${kind.name} ${size.width.toInt()}x${size.height.toInt()} ${dir.name} ${b.name}: no overflow',
              (tester) async {
            final overflows = <String>[];
            await _pump(tester,
                kind: kind,
                size: size,
                dir: dir,
                brightness: b,
                overflows: overflows,
                initial: PicPosInvoiceInitial(
                  partyId: 7,
                  warehouseId: 2,
                  supplierInvoiceNumber: 'S-1',
                  lines: const [
                    PicPosInvoiceLine(
                      productId: 1,
                      productName: 'ورق طباعة A4',
                      quantity: 2,
                      unitPrice: 60,
                    ),
                  ],
                ));
            // A partly-paid invoice shows the payment progress bar too — the
            // tallest payment-card state.
            debugDefaultTargetPlatformOverride = null;
            expect(overflows, isEmpty, reason: overflows.join('\n'));
          });
        }
      }
    }
  }

  // The empty form (no party, no lines, nothing paid) is the state the visual
  // E2E opens first: the payment card overflowed by 8px there.
  for (final kind in PicPosInvoiceKind.values) {
    for (final size in sizes) {
      for (final dir in TextDirection.values) {
        testWidgets(
            'empty ${kind.name} ${size.width.toInt()}x${size.height.toInt()} ${dir.name}: no overflow',
            (tester) async {
          final overflows = <String>[];
          await _pump(tester,
              kind: kind,
              size: size,
              dir: dir,
              brightness: Brightness.dark,
              overflows: overflows);
          debugDefaultTargetPlatformOverride = null;
            expect(overflows, isEmpty, reason: overflows.join('\n'));
        });
      }
    }
  }
}