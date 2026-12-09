// مُبلِّغُ التعبئة المسبقة للشاشات ذات `ScreenId` (ج2/ج3): استهلاكٌ مرّةً
// واحدة، وعزلٌ بين الشاشات، وتبليغٌ دائم، ومهلةٌ للطلب الذي لم يُستهلَك.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/providers/pending_screen_prefill.dart';

void main() {
  const a = ScreenPrefill(tab: 'incomeStatement');
  const b = ScreenPrefill(accountQuery: 'الصندوق');

  test('take يستهلك الطلبَ مرّةً واحدة', () {
    final p = PendingScreenPrefill();
    p.request(ScreenId.financialStatements, a);
    expect(p.take(ScreenId.financialStatements), same(a));
    expect(p.take(ScreenId.financialStatements), isNull);
  });

  test('طلبُ شاشةٍ لا يُستهلَك من شاشةٍ أخرى ويبقى لصاحبه', () {
    final p = PendingScreenPrefill();
    p.request(ScreenId.generalLedger, b);
    expect(p.take(ScreenId.trialBalance), isNull);
    expect(p.take(ScreenId.financialStatements), isNull);
    expect(p.take(ScreenId.generalLedger), same(b));
  });

  test('طلبٌ ثانٍ لنفس الشاشة يحلّ محلّ الأول', () {
    final p = PendingScreenPrefill();
    p.request(ScreenId.generalLedger, a);
    p.request(ScreenId.generalLedger, b);
    expect(p.take(ScreenId.generalLedger), same(b));
    expect(p.take(ScreenId.generalLedger), isNull);
  });

  test('المستمعون يُبلَّغون في كلّ طلب ولو بنفس القيمة', () {
    final p = PendingScreenPrefill();
    var n = 0;
    p.addListener(() => n++);
    p.request(ScreenId.generalLedger, b);
    p.request(ScreenId.generalLedger, b);
    expect(n, 2);
  });

  test('طلبٌ تجاوز المهلة لا يُطبَّق على فتحٍ لاحقٍ يدويّ', () {
    var now = DateTime(2026, 3, 18, 10);
    final p = PendingScreenPrefill(
        ttl: const Duration(minutes: 2), clock: () => now);
    p.request(ScreenId.generalLedger, b);
    now = now.add(const Duration(minutes: 3));
    expect(p.take(ScreenId.generalLedger), isNull);
    p.request(ScreenId.generalLedger, b);
    now = now.add(const Duration(minutes: 1));
    expect(p.take(ScreenId.generalLedger), same(b));
  });

  test('clear يصفّر بلا استهلاك', () {
    final p = PendingScreenPrefill();
    p.request(ScreenId.generalLedger, b);
    p.clear();
    expect(p.take(ScreenId.generalLedger), isNull);
  });

  group('ScreenPrefill.isEmpty', () {
    test('بلا حقول ⇒ فارغ', () => expect(const ScreenPrefill().isEmpty, isTrue));
    for (final p in <ScreenPrefill>[
      ScreenPrefill(range: DateTimeRange(start: DateTime(2026), end: DateTime(2026, 2))),
      ScreenPrefill(asOf: DateTime(2026)),
      const ScreenPrefill(partyQuery: 'x'),
      const ScreenPrefill(accountQuery: 'x'),
      const ScreenPrefill(productQuery: 'x'),
      const ScreenPrefill(tab: 'cashFlows'),
    ]) {
      test('حقلٌ واحدٌ ⇒ غيرُ فارغ', () => expect(p.isEmpty, isFalse));
    }
  });
}
