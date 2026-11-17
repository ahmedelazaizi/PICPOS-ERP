import 'pos_cash_tender.dart';

/// Payment allocation sent to the server. Costs and credit limits stay server-owned.
class PosPaymentPart {
  const PosPaymentPart({required this.method, required this.amount, this.safeId,
    this.reference = ''});
  final String method;
  final double amount;
  final int? safeId;
  final String reference;

  String get bucket => switch (method) {
    'cash' => 'cash',
    'click' => 'click',
    _ => 'bank',
  };
}

class PosPayment {
  const PosPayment({required this.method, this.parts = const [], this.customerId,
    this.tendered});
  final String method;
  final List<PosPaymentPart> parts;
  final int? customerId;

  /// Cash physically received (pure `cash` only). Sent as `tendered`; the server
  /// computes and validates the change. Never written to `notes` from the phone.
  final double? tendered;

  Map<String, Object?> payload(double total, {required bool online}) {
    if (!online && method != 'cash') {
      throw const FormatException('paymentOnlineRequired');
    }
    if (method == 'credit') {
      if (customerId == null || customerId! <= 0) throw const FormatException('paymentCustomerRequired');
      return {'paymentMethod': method, 'customerId': customerId, 'paid': 0,
        'cashAmount': 0, 'bankAmount': 0, 'clickAmount': 0};
    }
    if (parts.isEmpty || (method == 'mixed' && parts.length < 2)) {
      throw const FormatException('paymentSplitRequired');
    }
    final buckets = <String>{};
    var sum = 0.0;
    for (final part in parts) {
      if (!const {'cash', 'card', 'bank', 'click', 'transfer'}.contains(part.method) ||
          !part.amount.isFinite || part.amount <= 0 || part.safeId == null ||
          !buckets.add(part.bucket)) {
        throw const FormatException('paymentInvalid');
      }
      if (const {'click', 'transfer'}.contains(part.method) && part.reference.trim().isEmpty) {
        throw const FormatException('paymentReferenceRequired');
      }
      sum += part.amount;
    }
    if ((sum - total).abs() > 0.005 || !total.isFinite || total <= 0 ||
        (method != 'mixed' && (parts.length != 1 || parts.single.method != method))) {
      throw const FormatException('paymentSumMismatch');
    }
    final received = method == 'cash' ? tendered : null;
    if (received != null && (!received.isFinite || received < 0)) {
      throw const FormatException('paymentTenderInvalid');
    }
    if (received != null && PosCashTender.isBelowDue(received, total)) {
      throw const FormatException('paymentTenderBelowDue');
    }
    return {
      'paymentMethod': method, 'paid': total,
      'tendered': ?received,
      if (customerId != null) 'customerId': customerId,
      'cashAmount': 0, 'bankAmount': 0, 'clickAmount': 0,
      for (final part in parts) ...{
        '${part.bucket}Amount': part.amount,
        '${part.bucket}SafeId': part.safeId,
      },
      'paymentParts': [for (final part in parts) {
        'method': part.method, 'amount': part.amount, 'safeId': part.safeId,
        if (part.reference.trim().isNotEmpty) 'reference': part.reference.trim(),
      }],
      'notes': parts.map((part) => '${part.method}: ${part.amount.toStringAsFixed(2)}'
        '${part.reference.trim().isEmpty ? '' : ' #${part.reference.trim()}'}').join(' | '),
    };
  }
}
