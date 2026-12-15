// FYA-D / d7: the pure rules of the grace period.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_pending.dart';

void main() {
  final created = DateTime.utc(2027, 1, 1, 8);

  test('the grace period is one named constant of 30 days', () {
    expect(kFyPendingGraceDays, 30);
    expect(fyPendingDeadline(created), DateTime.utc(2027, 1, 31, 8));
  });

  test('the deadline is inside, one second after is out', () {
    final d = fyPendingDeadline(created);
    expect(fyPendingPastGrace(createdUtc: created, nowUtc: d), isFalse);
    expect(
        fyPendingPastGrace(
            createdUtc: created, nowUtc: d.add(const Duration(seconds: 1))),
        isTrue);
    expect(fyPendingPastGrace(createdUtc: created, nowUtc: created), isFalse);
  });

  test('a clock before the creation never refuses; a floor lifts the clock',
      () {
    final back = created.subtract(const Duration(days: 9));
    expect(fyPendingPastGrace(createdUtc: created, nowUtc: back), isFalse);
    expect(
        fyPendingPastGrace(
            createdUtc: created,
            nowUtc: back,
            trustedFloor: created.add(const Duration(days: 40))),
        isTrue);
    expect(
        fyPendingPastGrace(
            createdUtc: created,
            nowUtc: back,
            trustedFloor: created.add(const Duration(days: 5))),
        isFalse);
  });

  test('days left', () {
    expect(
        fyPendingDaysLeft(
            createdUtc: created, nowUtc: created.add(const Duration(days: 10))),
        20);
    expect(fyPendingDaysLeft(createdUtc: created, nowUtc: created), 30);
    expect(
        fyPendingDaysLeft(
            createdUtc: created, nowUtc: created.add(const Duration(days: 31))),
        isNegative);
  });

  test('keys and the message', () {
    expect(fyPendingKey(globalId: 'g1', yearId: 3), 'fy_activation.pending.g1');
    expect(fyPendingKey(globalId: null, yearId: 3), 'fy_activation.pending.id3');
    expect(fyPendingKeysOf(globalId: 'g1', yearId: 3),
        ['fy_activation.pending.g1', 'fy_activation.pending.id3']);
    expect(kFyPendingBlockedMessage,
        'سنة مالية أُنشئت تلقائياً وتنتظر رمز تفعيل من Avalon. فعّلها لمتابعة القيود اليدوية وإقفال الفترات.');
    expect(parseFyPendingCreated('nonsense'), isNull);
    expect(parseFyPendingCreated('2027-01-01T08:00:00Z'), created);
  });
}
