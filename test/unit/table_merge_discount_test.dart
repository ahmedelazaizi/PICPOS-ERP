// قاعدةُ خصم الدمج (قرار المالك: يُنقل خصمُ المصدر ولا يسقط) — اختبارٌ خالص
// على `MergeDiscountPlan.resolve`.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/table_merge_discount.dart';

MergeDiscountPlan r(String? st, double sv, String? tt, double tv, double sub) =>
    MergeDiscountPlan.resolve(
        sourceType: st,
        sourceValue: sv,
        targetType: tt,
        targetValue: tv,
        subtotal: sub);

void main() {
  test('لا خصمَ على أيٍّ منهما', () {
    final p = r(null, 0, null, 0, 100);
    expect(p.hasDiscount, isFalse);
    expect(p.sourceHadDiscount, isFalse);
  });

  test('خصمُ المصدر وحده ينتقل كما هو (نسبة / مبلغ)', () {
    final pct = r('percent', 15, null, 0, 100);
    expect((pct.type, pct.value, pct.amount), ('percent', 15.0, 15.0));
    expect(pct.sourceHadDiscount, isTrue);
    final amt = r('amount', 12.5, null, 0, 100);
    expect((amt.type, amt.value), ('amount', 12.5));
  });

  test('خصمُ الهدف وحده يبقى ولا يُعدّ منقولاً', () {
    final p = r(null, 0, 'percent', 10, 100);
    expect((p.type, p.value), ('percent', 10.0));
    expect(p.sourceHadDiscount, isFalse);
    expect(p.changesTarget, isFalse);
  });

  test('نسبتان ⇒ الأكبر (في الاتجاهين)', () {
    expect(r('percent', 20, 'percent', 10, 100).value, 20);
    expect(r('percent', 5, 'percent', 10, 100).value, 10);
    expect(r('percent', 5, 'percent', 10, 100).type, 'percent');
  });

  test('مبلغان ⇒ مجموعٌ', () {
    final p = r('amount', 4, 'amount', 3, 100);
    expect((p.type, p.value), ('amount', 7.0));
  });

  test('نوعان مختلفان ⇒ تُحوَّل النسبةُ إلى مبلغٍ من المجموع المدمج وتُجمع', () {
    final p = r('percent', 10, 'amount', 5, 200);
    expect((p.type, p.value, p.amount), ('amount', 25.0, 25.0));
    final q = r('amount', 5, 'percent', 10, 200);
    expect((q.type, q.value), ('amount', 25.0));
  });

  test('القصُّ عند مجموع الأصناف', () {
    expect(r('percent', 90, 'amount', 5, 20).value, 20);
    expect(r('amount', 50, null, 0, 20).value, 20, reason: 'مبلغُ المصدر وحده مقصوص');
    expect(r('amount', 15, 'amount', 15, 20).value, 20);
  });

  test('قيمٌ غير صالحة تُعدّ لا خصم', () {
    expect(r('weird', 5, 'amount', 3, 100).sourceHadDiscount, isFalse);
    expect(r('percent', 0, 'amount', 3, 100).type, 'amount');
  });

  test('describe يعرض النسبةَ بـ٪ والمبلغَ بدونها', () {
    expect(MergeDiscountPlan.describe('percent', 10), '10٪');
    expect(MergeDiscountPlan.describe('amount', 7.5), '7.5');
    expect(MergeDiscountPlan.describe(null, 0), '0');
  });
}
