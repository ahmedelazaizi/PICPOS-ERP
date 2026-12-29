import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart' show saleLineGlobalId;
import '../../data/database/database.dart';

/// حد `config_json` (التصميم §1-هـ).
const int kSaleLineConfigMaxBytes = 8 * 1024;

/// مفاتيح حقول 203 في سطر حمولة `POST /api/sales` (كلها اختيارية).
const _priceListId = 'priceListId';
const _offerId = 'offerId';
const _config = 'config';
const _parentLineGlobalId = 'parentLineGlobalId';
const _originalLineGlobalId = 'originalLineGlobalId';

/// حقول 203 لسطر محفوظ كما تسافر في الحمولة؛ الفارغ لا يُرسل.
Map<String, dynamic> saleLineV203Json(SalesInvoiceItem line) => {
      _priceListId: ?line.priceListId,
      _offerId: ?line.offerId,
      _config: ?line.configJson,
      _parentLineGlobalId: ?line.parentLineGlobalId,
      _originalLineGlobalId: ?line.originalLineGlobalId,
    };

int? _id(Object? raw) {
  final id = raw is num ? raw.toInt() : int.tryParse('$raw');
  return id != null && id > 0 ? id : null;
}

String? _text(Object? raw) =>
    raw is String && raw.trim().isNotEmpty ? raw.trim() : null;

/// [line] ومعه حقول 203 من سطر الحمولة [data]. الغائب لا يُكتب: على التحديث يبقى
/// المحفوظ، وعلى الإدراج يولد فارغاً.
SalesInvoiceItemsCompanion withSaleLineV203(
        SalesInvoiceItemsCompanion line, Map<String, dynamic> data) =>
    line.copyWith(
      priceListId: Value.absentIfNull(_id(data[_priceListId])),
      offerId: Value.absentIfNull(_id(data[_offerId])),
      configJson: Value.absentIfNull(_text(data[_config])),
      parentLineGlobalId: Value.absentIfNull(_text(data[_parentLineGlobalId])),
      originalLineGlobalId:
          Value.absentIfNull(_text(data[_originalLineGlobalId])),
    );

/// سطرُ مرتجعٍ ومعه تكوينُه وسطرُ البيع الذي يسمّيه؛ لا قائمةَ سعرٍ له ولا عرض.
SalesInvoiceItemsCompanion withReturnLineV203(
        SalesInvoiceItemsCompanion line, Map<String, dynamic> data) =>
    line.copyWith(
      configJson: Value.absentIfNull(_text(data[_config])),
      originalLineGlobalId:
          Value.absentIfNull(_text(data[_originalLineGlobalId])),
    );

/// أول سبب يمنع حفظ [lines] كما أُرسلت، أو `null`. يُرفض صراحة ولا يُسقط الحقل:
/// سطر فقد أباه أو تكوينه يُحفظ وجبةً ناقصة بلا أثر.
String? invalidSaleLineV203(
    String? invoiceGlobalId, List<Map<String, dynamic>> lines) {
  for (final (index, data) in lines.indexed) {
    final config = _text(data[_config]);
    if (config != null) {
      if (utf8.encode(config).length > kSaleLineConfigMaxBytes) {
        return 'items[$index].$_config';
      }
      try {
        if (jsonDecode(config) is! Map) return 'items[$index].$_config';
      } on FormatException {
        return 'items[$index].$_config';
      }
    } else if (data[_config] != null) {
      return 'items[$index].$_config';
    }
    final parent = _text(data[_parentLineGlobalId]);
    if (parent == null) continue;
    final known = invoiceGlobalId != null &&
        Iterable<int>.generate(lines.length).any((i) =>
            i != index && saleLineGlobalId(invoiceGlobalId, i) == parent);
    if (!known) return 'items[$index].$_parentLineGlobalId';
  }
  return null;
}