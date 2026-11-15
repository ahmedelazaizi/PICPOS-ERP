import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/sales/pos_payment.dart';

void main() {
  for (final method in ['cash', 'card', 'bank', 'click', 'transfer']) {
    test('$method routes the exact total to its safe and preserves reference', () {
      final part = PosPaymentPart(method: method, amount: 12.5, safeId: 7, reference: 'REF-12');
      final payload = PosPayment(method: method, parts: [part]).payload(12.5, online: true);
      expect(payload['paid'], 12.5);
      expect(payload['${part.bucket}SafeId'], 7);
      expect(payload['${part.bucket}Amount'], 12.5);
      expect((payload['paymentParts'] as List).single, containsPair('reference', 'REF-12'));
      if (method != 'cash') expect(payload['cashAmount'], 0);
    });
  }
  test('mixed routes cash and Click separately without increasing drawer cash', () {
    final payload = const PosPayment(method: 'mixed', parts: [
      PosPaymentPart(method: 'cash', amount: 3, safeId: 1),
      PosPaymentPart(method: 'click', amount: 7, safeId: 2, reference: 'C-7'),
    ]).payload(10, online: true);
    expect(payload['cashAmount'], 3);
    expect(payload['clickAmount'], 7);
    expect(payload['clickSafeId'], 2);
    expect(payload['paid'], 10);
  });
  for (final scenario in <String, PosPayment>{
    'split needs two parts': const PosPayment(method: 'mixed', parts: [PosPaymentPart(method: 'cash', amount: 10, safeId: 1)]),
    'split must sum to total': const PosPayment(method: 'mixed', parts: [PosPaymentPart(method: 'cash', amount: 5, safeId: 1), PosPaymentPart(method: 'card', amount: 2, safeId: 2)]),
    'credit needs customer': const PosPayment(method: 'credit'),
    'credit rejects unregistered zero customer': const PosPayment(method: 'credit', customerId: 0),
    'Click needs reference': const PosPayment(method: 'click', parts: [PosPaymentPart(method: 'click', amount: 10, safeId: 2)]),
    'transfer needs reference': const PosPayment(method: 'transfer', parts: [PosPaymentPart(method: 'transfer', amount: 10, safeId: 2)]),
    'bank needs account': const PosPayment(method: 'card', parts: [PosPaymentPart(method: 'card', amount: 10)]),
    'negative amount rejected': const PosPayment(method: 'cash', parts: [PosPaymentPart(method: 'cash', amount: -10, safeId: 1)]),
    'duplicate settlement bucket rejected': const PosPayment(method: 'mixed', parts: [PosPaymentPart(method: 'card', amount: 5, safeId: 1), PosPaymentPart(method: 'transfer', amount: 5, safeId: 2, reference: 'T')]),
  }.entries) {
    test(scenario.key, () => expect(() => scenario.value.payload(10, online: true), throwsFormatException));
  }
  test('registered customer credit has no cash or immediate payment', () {
    final payload = const PosPayment(method: 'credit', customerId: 4).payload(10, online: true);
    expect(payload, containsPair('customerId', 4));
    expect(payload['paid'], 0);
    expect(payload['cashAmount'], 0);
  });
  for (final method in ['card', 'click', 'transfer', 'mixed', 'credit']) {
    test('$method is never eligible for offline queue', () {
      expect(() => PosPayment(method: method, customerId: 1).payload(10, online: false), throwsFormatException);
    });
  }
  test('cash offline payload is unchanged financially', () {
    final payload = const PosPayment(method: 'cash', parts: [PosPaymentPart(method: 'cash', amount: 10, safeId: 1)]).payload(10, online: false);
    expect(payload['cashAmount'], 10);
    expect(payload['cashSafeId'], 1);
    expect(payload['paid'], 10);
  });
}
