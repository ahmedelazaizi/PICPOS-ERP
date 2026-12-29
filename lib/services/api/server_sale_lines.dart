// The one reader of the money and quantities of POST /api/sales,
// /api/sales/return and /api/sales/exchange. The guards and the invoice maths
// must see the same number: "Infinity" used to be a high price for the guard and
// zero for the maths. A figure that is not a finite number ≥ 0 is refused with
// 422 before either of them, and a unit factor is never the device's word.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import 'sale_line_v203_fields.dart';
import 'server_sale_cost.dart';
import 'server_sale_unit_factor.dart';
import 'server_totals_guard.dart';

const String kInvalidSaleValueCode = 'invalid_sale_value';

/// A payload line with its product resolved on this host.
typedef SentSaleLine = ({int productId, Map<String, dynamic> data});

const _lineAmounts = [
  'quantity',
  'unitPrice',
  'discount',
  'total',
  'quantityInBase',
  'taxRate',
  'taxAmount',
];

const _headerAmounts = [
  'subtotal',
  'tax',
  'total',
  'paid',
  'deliveryFee',
  'cashAmount',
  'bankAmount',
  'clickAmount',
  'loyaltyRedeemValue',
  'exchangeRate',
  'discount',
];

/// Float dust below zero is not a negative figure.
const double _dust = -1e-9;

bool _absent(Object? raw) => raw == null || (raw is String && raw.trim().isEmpty);

/// The header fields of [data] that hold no usable figure. A return's own
/// discount may be negative: it carries the share of the delivery fee.
List<String> invalidSaleHeader(Map<String, dynamic> data,
    {bool isReturn = false}) {
  bool bad(String key, {bool signed = false}) {
    if (_absent(data[key])) return false;
    final value = finiteAmount(data[key]);
    return value == null || (!signed && value < _dust);
  }

  return [
    for (final key in _headerAmounts)
      if (bad(key, signed: isReturn && key == 'discount')) key,
    if (bad('roundingAdjustment', signed: true)) 'roundingAdjustment',
  ];
}

/// The same for the lines, named `items[i].field`.
///
/// ن1: devices not updated yet take the discount of a sold line, a percentage,
/// for an amount: 5.000 less 10% comes back as 5 − 10 = −5.000. The main works
/// both figures out itself (`returnLinesAsSold`), so on a return their sign says
/// nothing.
List<String> invalidSaleLines(List<dynamic> lines, {bool isReturn = false}) {
  bool bad(String key, Object? raw) {
    if (_absent(raw)) return false;
    final value = finiteAmount(raw);
    final signed = isReturn && (key == 'discount' || key == 'total');
    return value == null || (!signed && value < _dust);
  }

  return [
    for (final (index, line) in lines.indexed)
      if (line is! Map)
        'items[$index]'
      else
        for (final key in _lineAmounts)
          if (bad(key, line[key])) 'items[$index].$key',
  ];
}

Response invalidSaleValueResponse(List<String> fields) => Response(
      422,
      body: jsonEncode({
        'success': false,
        'error': kInvalidSaleValueCode,
        'code': kInvalidSaleValueCode,
        'message': 'في الفاتورة سعرٌ أو كميةٌ أو مبلغٌ غير صالح.',
        'fields': fields,
      }),
      headers: {'content-type': 'application/json'},
    );

double _amount(Map<String, dynamic> line, String key, [double absent = 0]) =>
    finiteAmount(line[key]) ?? absent;

SalesInvoiceItemsCompanion _item(SentSaleLine line, double factor) {
  final m = line.data;
  return SalesInvoiceItemsCompanion(
    productId: Value(line.productId),
    quantity: Value(_amount(m, 'quantity')),
    unitPrice: Value(_amount(m, 'unitPrice')),
    discount: Value(_amount(m, 'discount')),
    total: Value(_amount(m, 'total')),
    costPrice: untrustedSaleCost(m['costPrice']),
    quantityInBase: Value(factor),
    taxRate: Value(_amount(m, 'taxRate')),
    taxAmount: Value(_amount(m, 'taxAmount')),
    note: Value(m['note'] as String?),
  );
}

/// Sale [lines] as the guards read them. The factor comes from the catalogue;
/// only a line this host itself recognises as a component of a meal keeps the
/// sent one, and `requireComboLines` then holds it to the meal's definition.
Future<List<SalesInvoiceItemsCompanion>> parseSaleLines(
  AppDatabase db,
  List<SentSaleLine> lines, {
  required String? invoiceGid,
  required DateTime at,
}) async {
  final meals = await db.comboSaleLines([
    for (final l in lines) withSaleLineV203(_item(l, 1), l.data),
  ], invoiceGid, at: at);
  return [
    for (final (index, line) in lines.indexed)
      _item(
        line,
        meals.portions.contains(index)
            ? _amount(line.data, 'quantityInBase', 1)
            : await serverSaleUnitFactor(db, line.productId, line.data),
      ),
  ];
}

/// Return [lines]: the return guard holds quantity × factor to what was sold.
/// They keep their configuration and the sold line they name, which is what
/// brings the right add-ons and materials back.
List<SalesInvoiceItemsCompanion> parseReturnLines(List<SentSaleLine> lines) => [
      for (final line in lines)
        withReturnLineV203(
            _item(line, _amount(line.data, 'quantityInBase', 1)), line.data),
    ];
