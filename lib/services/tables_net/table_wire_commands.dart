// أوامرُ الطاولة والمطبخ والدفع على السلك. تُستورَد عبر `table_wire.dart`.
//
// `toBody()` لا يحمل معاملاتِ المسار ولا الترويسات؛ و[TableCommand.parse] يعيد
// بناءَ الأمر من الثلاثة، فالتحويلان في موضعٍ واحدٍ للمسارات والعملاء.
import 'dart:convert';

import '../../domain/models/line_extras.dart';
import 'table_wire.dart';

part 'table_wire_meta_commands.dart';

String _reqString(Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v is String && v.isNotEmpty) return v;
  throw TableApiException(TableErrorCode.validationFailed);
}

num _reqNum(Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v is num && v.isFinite) return v;
  throw TableApiException(TableErrorCode.validationFailed);
}

bool _reqBool(Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v is bool) return v;
  throw TableApiException(TableErrorCode.validationFailed);
}

List<Map<String, dynamic>> _reqList(Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v is List && v.every((e) => e is Map)) {
    return [for (final e in v) Map<String, dynamic>.from(e as Map)];
  }
  throw TableApiException(TableErrorCode.validationFailed);
}

/// أساسُ كلِّ أمرٍ كاتب.
sealed class TableCommand {
  TableCommand({required this.idempotencyKey, this.approvalProof});

  /// يُولَّد بـ[newTableCommandKey] مرّةً ويبقى نفسُه عند إعادة المحاولة.
  final String idempotencyKey;

  /// إثباتُ موافقة المدير الموقَّع؛ يسافر ترويسةً `x-approval-proof`.
  final String? approvalProof;

  TableOp get op;
  Map<String, String> get pathParams;
  Map<String, dynamic> toBody();

  /// قيمةُ `processed_messages.action_type`.
  String get actionType => 'tables.${op.name}';

  /// يميّز إعادةَ الأمر من إعادةِ استعمال المفتاح لأمرٍ آخر.
  String get fingerprint => jsonEncode([op.name, pathParams, toBody()]);

  /// على الرئيسي: من المسار والجسم والترويسة. يرمي `validation_failed`.
  static TableCommand parse(
    TableOp op, {
    required Map<String, String> params,
    required Map<String, dynamic> body,
    required String? idempotencyKey,
    String? approvalProof,
  }) {
    if (idempotencyKey == null || idempotencyKey.isEmpty) {
      throw TableApiException(TableErrorCode.validationFailed);
    }
    String p(String name) => _reqString(params, name);
    final k = idempotencyKey;
    final a = approvalProof;
    return switch (op) {
      TableOp.open || TableOp.openOnPaid => OpenTableCommand(
          idempotencyKey: k,
          approvalProof: a,
          tableGid: p('tableGid'),
          onPaidTable: op == TableOp.openOnPaid,
          guestCount: _reqNum(body, 'guestCount').toInt(),
          waiterUserId: (body['waiterUserId'] as num?)?.toInt(),
        ),
      TableOp.setStatus => SetTableStatusCommand(
          idempotencyKey: k,
          approvalProof: a,
          tableGid: p('tableGid'),
          status: _reqString(body, 'status'),
        ),
      TableOp.cart => SubmitTableCartCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          base: {
            for (final r in _reqList(body, 'base'))
              _reqNum(r, 'productId').toInt():
                  _reqNum(r, 'quantity').toDouble(),
          },
          lines: _reqList(body, 'lines').map(TableCartLine.fromJson).toList(),
          baseLines: body['baseLines'] == null
              ? null
              : _reqList(body, 'baseLines')
                  .map(TableCartLine.fromJson)
                  .toList(),
          sendToKitchen: _reqBool(body, 'sendToKitchen'),
          orderType: body['orderType'] as String?,
          orderNote: body['orderNote'] as String?,
        ),
      TableOp.discardEmptyOrder => DiscardEmptyOrderCommand(
          idempotencyKey: k, approvalProof: a, orderGid: p('orderGid')),
      TableOp.discount => SetOrderDiscountCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          type: body['type'] as String?,
          value: _reqNum(body, 'value').toDouble(),
        ),
      TableOp.tax => SetOrderTaxCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          enabled: _reqBool(body, 'enabled'),
        ),
      TableOp.itemNotes => SetItemNotesCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          itemGid: p('itemGid'),
          notes: body['notes'] as String?,
        ),
      TableOp.billRequest => RequestBillCommand(
          idempotencyKey: k, approvalProof: a, orderGid: p('orderGid')),
      TableOp.transfer => TransferOrderCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          toTableGid: _reqString(body, 'toTableGid'),
          itemQuantities: body['items'] == null
              ? null
              : {
                  for (final r in _reqList(body, 'items'))
                    _reqString(r, 'itemGid'):
                        _reqNum(r, 'quantity').toDouble(),
                },
        ),
      TableOp.merge => MergeOrdersCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          targetOrderGid: _reqString(body, 'targetOrderGid'),
        ),
      TableOp.cancel => CancelOrderCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          reason: _optString(body, 'reason')),
      TableOp.close => CloseOrderCommand(
          idempotencyKey: k, approvalProof: a, orderGid: p('orderGid')),
      TableOp.reservePayment => ReservePaymentCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: p('orderGid'),
          parts: _reqList(body, 'parts').map(TablePaymentPart.fromJson).toList(),
        ),
      TableOp.releasePayment => ReleasePaymentCommand(
          idempotencyKey: k,
          approvalProof: a,
          paymentGid: p('paymentGid'),
          reason: _reqString(body, 'reason'),
        ),
      TableOp.confirmPayment => ConfirmPaymentCommand(
          idempotencyKey: k,
          approvalProof: a,
          paymentGid: p('paymentGid'),
          invoiceGlobalId: _reqString(body, 'invoiceGlobalId'),
        ),
      TableOp.resolvePayment => ResolvePaymentCommand(
          idempotencyKey: k,
          approvalProof: a,
          paymentGid: p('paymentGid'),
          reason: _reqString(body, 'reason'),
          invoiceGlobalId: body['invoiceGlobalId'] == null
              ? null
              : _reqString(body, 'invoiceGlobalId'),
        ),
      TableOp.workOrderStatus => SetWorkOrderStatusCommand(
          idempotencyKey: k,
          approvalProof: a,
          workOrderGid: p('workOrderGid'),
          status: _reqString(body, 'status'),
        ),
      TableOp.reprint => ReprintWorkOrderCommand(
          idempotencyKey: k,
          approvalProof: a,
          workOrderGid: p('workOrderGid'),
        ),
      TableOp.guests ||
      TableOp.customer ||
      TableOp.book ||
      TableOp.cancelBooking ||
      TableOp.seatBooking ||
      TableOp.noShowBooking =>
        _parseMetaCommand(op,
            param: p, body: body, idempotencyKey: k, approvalProof: a),
      // القراءتان ليستا أمرين.
      TableOp.live || TableOp.paymentStatus => throw ArgumentError.value(op),
    };
  }
}

/// أمرٌ على طاولة.
sealed class TableTargetCommand extends TableCommand {
  TableTargetCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required this.tableGid,
  });
  final String tableGid;
  @override
  Map<String, String> get pathParams => {'tableGid': tableGid};
}

/// أمرٌ على طلبٍ قائم.
sealed class TableOrderCommand extends TableCommand {
  TableOrderCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required this.orderGid,
  });
  final String orderGid;
  @override
  Map<String, String> get pathParams => {'orderGid': orderGid};
  @override
  Map<String, dynamic> toBody() => const {};
}

/// فتحُ طاولة (`openTable`)، أو طلبٌ جديدٌ على مدفوعة
/// (`openNewOrderOnPaidTable`). نسبةُ الضريبة **لا تُرسَل**: يقرؤها الرئيسي.
final class OpenTableCommand extends TableTargetCommand {
  OpenTableCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.tableGid,
    required this.guestCount,
    this.waiterUserId,
    this.onPaidTable = false,
  });
  final int guestCount;

  /// معرّفُ النادل على الرئيسي (المستخدمون يتبنّون معرّفَ الخادم).
  final int? waiterUserId;
  final bool onPaidTable;

  @override
  TableOp get op => onPaidTable ? TableOp.openOnPaid : TableOp.open;
  @override
  Map<String, dynamic> toBody() =>
      {'guestCount': guestCount, 'waiterUserId': ?waiterUserId};
}

/// بين `available` و`out_of_service`، ومن الحالة القديمة `cleaning` إلى متاحة.
final class SetTableStatusCommand extends TableTargetCommand {
  SetTableStatusCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.tableGid,
    required this.status,
  });
  final String status;
  @override
  TableOp get op => TableOp.setStatus;
  @override
  Map<String, dynamic> toBody() => {'status': status};
}

/// سطرُ سلّةٍ (نظيرُ `KitchenCartLine`).
class TableCartLine {
  const TableCartLine({
    required this.productId,
    this.productGid,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    this.taxRate = 0,
    this.note,
    this.extras = LineExtras.plain,
  });

  /// معرّفُ الصنف على الرئيسي؛ ويُقدَّم [productGid] عليه متى وُجد.
  final int productId;
  final String? productGid;
  final String productName;
  final double quantity;

  /// سعرُ الفرعي كما اليوم. **يُهمَل من الهاتف** ويُعاد تسعيرُه على الرئيسي.
  final double unitPrice;

  /// مئويّةٌ (16 لا 0.16).
  final double taxRate;
  final String? note;

  /// وحدتُه وتكوينُه وعرضُه: ما يقوله الجهاز، ويسوّيه الرئيسي قبل الحفظ. غيابُها
  /// من جهازٍ أقدم = حبّةٌ بلا تكوين.
  final LineExtras extras;

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'productGid': ?productGid,
        'productName': productName,
        'quantity': quantity,
        'unitPrice': unitPrice,
        'taxRate': taxRate,
        'note': ?note,
        ...extras.toJson(),
      };

  factory TableCartLine.fromJson(Map<String, dynamic> m) {
    final quantity = _reqNum(m, 'quantity').toDouble();
    final unitPrice = _reqNum(m, 'unitPrice').toDouble();
    if (quantity <= 0 || unitPrice < 0) {
      throw TableApiException(TableErrorCode.validationFailed);
    }
    final LineExtras extras;
    try {
      extras = LineExtras.fromJson(m);
    } on FormatException {
      throw TableApiException(TableErrorCode.validationFailed);
    }
    return TableCartLine(
      productId: _reqNum(m, 'productId').toInt(),
      productGid: m['productGid'] as String?,
      productName: m['productName'] as String? ?? '',
      quantity: quantity,
      unitPrice: unitPrice,
      taxRate: (m['taxRate'] as num?)?.toDouble() ?? 0,
      note: m['note'] as String?,
      extras: extras,
    );
  }
}

/// مطابقةُ الطلب مع السلّة، ومع [sendToKitchen] إنشاءُ التذاكر وطباعتُها.
///
/// السلّةُ **حالةٌ مطلوبةٌ كاملة**، فسلّةٌ قديمةٌ تحذف ما أضافه جهازٌ آخر. لذلك
/// يحمل الأمرُ [base] (كمّيةُ كلِّ صنفٍ كما حُمِّلت)، ويرفض الرئيسي بـ
/// `table_order_changed` إن خالفت كمّياتِه الحالية.
final class SubmitTableCartCommand extends TableOrderCommand {
  SubmitTableCartCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.base,
    required this.lines,
    this.baseLines,
    required this.sendToKitchen,
    this.orderType,
    this.orderNote,
  });

  /// `productId → الكمّيةُ` على الطلب لحظةَ تحميل السلّة (فارغةٌ لطلبٍ جديد).
  final Map<int, double> base;
  final List<TableCartLine> lines;

  /// سطورُ الطلب لحظةَ تحميل السلّة بأسعارها ونصوصها. وجودُها يقول إن الجهازَ
  /// يعرف نصوصَ السطور، فيُطابَق بالسطر ويُكشَف تبدّلُ تكوينٍ بقيت كمّيّتُه.
  /// وغيابُها (هاتفٌ أو فرعيٌّ من إصدارٍ سابق) يعني المطابقةَ بالصنف وحدَه.
  final List<TableCartLine>? baseLines;
  final bool sendToKitchen;

  /// يُطبعان على تذكرة المطبخ.
  final String? orderType;
  final String? orderNote;

  @override
  TableOp get op => TableOp.cart;
  @override
  Map<String, dynamic> toBody() => {
        'base': [
          for (final e in base.entries)
            {'productId': e.key, 'quantity': e.value},
        ],
        'lines': [for (final l in lines) l.toJson()],
        if (baseLines != null)
          'baseLines': [for (final l in baseLines!) l.toJson()],
        'sendToKitchen': sendToKitchen,
        'orderType': ?orderType,
        'orderNote': ?orderNote,
      };
}

/// الخروجُ أو «مسحُ الطاولة»: يمسح بنودَ طلبٍ لم يُدفع منه شيءٌ **ولم يُرسَل
/// منه شيءٌ للمطبخ**، ويلغيه ويحرّر الطاولة. غيرُ ذلك `transitionRejected`.
final class DiscardEmptyOrderCommand extends TableOrderCommand {
  DiscardEmptyOrderCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
  });
  @override
  TableOp get op => TableOp.discardEmptyOrder;
}

final class SetOrderDiscountCommand extends TableOrderCommand {
  SetOrderDiscountCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.type,
    required this.value,
  });

  /// `percent` أو `amount` أو `null` (إلغاءُ الخصم).
  final String? type;
  final double value;
  @override
  TableOp get op => TableOp.discount;
  @override
  Map<String, dynamic> toBody() => {'type': type, 'value': value};
}

final class SetOrderTaxCommand extends TableOrderCommand {
  SetOrderTaxCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.enabled,
  });
  final bool enabled;
  @override
  TableOp get op => TableOp.tax;
  @override
  Map<String, dynamic> toBody() => {'enabled': enabled};
}

final class SetItemNotesCommand extends TableOrderCommand {
  SetItemNotesCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.itemGid,
    required this.notes,
  });
  final String itemGid;
  final String? notes;
  @override
  TableOp get op => TableOp.itemNotes;
  @override
  Map<String, String> get pathParams =>
      {'orderGid': orderGid, 'itemGid': itemGid};
  @override
  Map<String, dynamic> toBody() => {'notes': notes};
}

final class RequestBillCommand extends TableOrderCommand {
  RequestBillCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
  });
  @override
  TableOp get op => TableOp.billRequest;
}

/// نقلٌ كلّيّ (`transferOrder`) حين [itemQuantities] فارغةُ المرجع، وإلّا جزئيّ
/// (`partialTransferOrder`).
final class TransferOrderCommand extends TableOrderCommand {
  TransferOrderCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.toTableGid,
    this.itemQuantities,
  });
  final String toTableGid;

  /// `itemGid → الكمّية المنقولة`.
  final Map<String, double>? itemQuantities;
  @override
  TableOp get op => TableOp.transfer;
  @override
  Map<String, dynamic> toBody() => {
        'toTableGid': toTableGid,
        if (itemQuantities != null)
          'items': [
            for (final e in itemQuantities!.entries)
              {'itemGid': e.key, 'quantity': e.value},
          ],
      };
}

/// [orderGid] المصدرُ يُدمَج في [targetOrderGid]. نقلُ خصم المصدر يقرّره الرئيسي
/// من صلاحية الفاعل ([TableActor.canDiscount]).
final class MergeOrdersCommand extends TableOrderCommand {
  MergeOrdersCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.targetOrderGid,
  });
  final String targetOrderGid;
  @override
  TableOp get op => TableOp.merge;
  @override
  Map<String, dynamic> toBody() => {'targetOrderGid': targetOrderGid};
}

final class CancelOrderCommand extends TableOrderCommand {
  CancelOrderCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    this.reason,
  });

  /// يغيب من جهازٍ أقدم، ومن مسوّدةٍ لم يصل المطبخَ منها شيء.
  final String? reason;
  @override
  TableOp get op => TableOp.cancel;
  @override
  Map<String, dynamic> toBody() => {'reason': ?reason};
}

final class CloseOrderCommand extends TableOrderCommand {
  CloseOrderCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
  });
  @override
  TableOp get op => TableOp.close;
}

/// حصّةُ دفعٍ تُحجَز.
class TablePaymentPart {
  const TablePaymentPart({
    required this.paymentGid,
    required this.amount,
    this.splitLabel,
  });
  final String paymentGid;
  final double amount;
  final String? splitLabel;

  Map<String, dynamic> toJson() => {
        'paymentGid': paymentGid,
        'amount': amount,
        'splitLabel': ?splitLabel,
      };

  factory TablePaymentPart.fromJson(Map<String, dynamic> m) {
    final amount = _reqNum(m, 'amount').toDouble();
    if (amount <= 0) throw TableApiException(TableErrorCode.validationFailed);
    return TablePaymentPart(
      paymentGid: _reqString(m, 'paymentGid'),
      amount: amount,
      splitLabel: m['splitLabel'] as String?,
    );
  }
}

/// حجزُ حصّةٍ أو **كلِّ حصص فاتورةٍ واحدةٍ دفعةً** (ذرّياً).
///
/// لكلِّ طلبٍ مجموعةُ حجزٍ معلّقةٌ واحدة: `SplitSettlementRunner` يحجز الحصصَ
/// كلَّها قبل الفاتورة، و`_reserve` القائمةُ ترفض حجزاً ثانياً؛ فالمجموعةُ تُمرَّر
/// هنا معاً.
final class ReservePaymentCommand extends TableOrderCommand {
  ReservePaymentCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.parts,
  });
  final List<TablePaymentPart> parts;
  @override
  TableOp get op => TableOp.reservePayment;
  @override
  Map<String, dynamic> toBody() =>
      {'parts': [for (final p in parts) p.toJson()]};
}

/// أمرٌ على دفعةٍ محجوزة.
sealed class TablePaymentCommand extends TableCommand {
  TablePaymentCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required this.paymentGid,
  });
  final String paymentGid;
  @override
  Map<String, String> get pathParams => {'paymentGid': paymentGid};
}

final class ReleasePaymentCommand extends TablePaymentCommand {
  ReleasePaymentCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.paymentGid,
    required this.reason,
  });
  final String reason;
  @override
  TableOp get op => TableOp.releasePayment;
  @override
  Map<String, dynamic> toBody() => {'reason': reason};
}

/// تثبيتُ حصّةٍ على فاتورةِ طاولةٍ **موجودةٍ على الرئيسي** (الاستئناف). المسارُ
/// العاديُّ هو [kSaleTablePaymentGidsField] داخل الفاتورة.
final class ConfirmPaymentCommand extends TablePaymentCommand {
  ConfirmPaymentCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.paymentGid,
    required this.invoiceGlobalId,
  });
  final String invoiceGlobalId;
  @override
  TableOp get op => TableOp.confirmPayment;
  @override
  Map<String, dynamic> toBody() => {'invoiceGlobalId': invoiceGlobalId};
}

/// حسمُ حجزٍ عالقٍ بيد مسؤول، ومعه بقيّةُ حصص فاتورته: تحريرٌ، أو ربطٌ
/// بـ[invoiceGlobalId] إن كانت فاتورتُه قد صدرت.
final class ResolvePaymentCommand extends TablePaymentCommand {
  ResolvePaymentCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.paymentGid,
    required this.reason,
    this.invoiceGlobalId,
  });
  final String reason;
  final String? invoiceGlobalId;
  @override
  TableOp get op => TableOp.resolvePayment;
  @override
  Map<String, dynamic> toBody() =>
      {'reason': reason, 'invoiceGlobalId': ?invoiceGlobalId};
}

/// أمرٌ على تذكرة مطبخ.
sealed class TableWorkOrderCommand extends TableCommand {
  TableWorkOrderCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required this.workOrderGid,
  });
  final String workOrderGid;
  @override
  Map<String, String> get pathParams => {'workOrderGid': workOrderGid};
}

/// `preparing` · `ready` · `served` · `cancelled`.
final class SetWorkOrderStatusCommand extends TableWorkOrderCommand {
  SetWorkOrderStatusCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.workOrderGid,
    required this.status,
  });
  final String status;
  @override
  TableOp get op => TableOp.workOrderStatus;
  @override
  Map<String, dynamic> toBody() => {'status': status};
}

/// طباعةٌ صريحةٌ من جديد. إعادةُ المفتاح نفسِه لا تطبع ثانيةً.
final class ReprintWorkOrderCommand extends TableWorkOrderCommand {
  ReprintWorkOrderCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.workOrderGid,
  });
  @override
  TableOp get op => TableOp.reprint;
  @override
  Map<String, dynamic> toBody() => const {};
}
