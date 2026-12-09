// ملف golden_e.jsonl: أسئلة الحسابات (ميزان المراجعة والقوائم المالية ودفتر
// الأستاذ) بالأربع لهجات، وتوقّعُ `tab` و`account` في الإجراء.
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

void main() {
  late KbIndex index;
  late LocalRetrievalEngine engine;
  late List<GoldenQuestion> qs;
  setUpAll(() {
    index =
        KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
    engine = LocalRetrievalEngine(index);
    qs = parseGolden(File('eval/golden_e.jsonl').readAsStringSync());
  });

  test('نحو 30 سؤالاً بالأربع لهجات وفيها سالبٌ وحجبٌ وإجراءاتٌ', () {
    expect(qs.length, greaterThanOrEqualTo(28));
    for (final d in kGoldenDialects) {
      expect(qs.where((q) => q.dialect == d).length, greaterThanOrEqualTo(5),
          reason: d);
    }
    expect(qs.where((q) => q.isNegative), isNotEmpty);
    expect(qs.where((q) => q.missing != null), isNotEmpty);
    expect(qs.where((q) => q.action != null).length, greaterThanOrEqualTo(24));
    expect(qs.where((q) => q.action?['tab'] != null), isNotEmpty);
    expect(qs.where((q) => q.action?['account'] != null), isNotEmpty);
  });

  test('كلها صحيحة 100% بما فيها معاملات الإجراء', () {
    final report = runGolden(engine, qs);
    expect(report.failures, isEmpty, reason: report.format());
    expect(report.overall.outcomeRate, 1.0);
  });

  test('توقّع tab و account يُقارَن فعلاً', () {
    GoldenResult run(Map<String, String> action) => runGoldenQuestion(
        engine,
        GoldenQuestion(
          id: 'x',
          question: 'قائمة الدخل للربع الأول',
          dialect: 'fusha',
          role: 'admin',
          screen: null,
          missing: null,
          tags: const [],
          known: null,
          expect: const ['report.income_statement'],
          action: action,
        ));
    expect(run({'tab': 'incomeStatement'}).correct, isTrue);
    expect(run({'tab': 'cashFlows'}).correct, isFalse);
    expect(run({'account': 'الصندوق'}).correct, isFalse);
  });
}
