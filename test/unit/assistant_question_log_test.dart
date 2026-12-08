// المساعد الذكي (د-5) — سجلُّ الأسئلة المحلّيّ: سطرُ JSON، قصٌّ إلى آخر N سطراً،
// وابتلاعُ الفشل (لا يعطّل المساعد).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/services/assistant/assistant_question_log.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('asst_log_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> entry(int i) => buildAssistantLogEntry(
        now: DateTime.utc(2026, 1, 1),
        question: 'q$i',
        context: const AssistantContext(currentScreenId: 'fiscalYear'),
        answer: const AssistantAnswer.unknown(),
      );

  test('🔴 سطرُ JSON بالحقول المتّفق عليها فقط', () async {
    final f = File('${dir.path}/l.jsonl');
    final log = AssistantQuestionLog(file: () async => f);
    await log.append(entry(1));
    final m = jsonDecode(f.readAsLinesSync().single) as Map<String, dynamic>;
    expect(m.keys.toSet(), {
      'ts', 'screenId', 'dialect', 'mode', 'question', 'answerKind',
      'topCardId', 'confidence',
    });
    expect(m['screenId'], 'fiscalYear');
    expect(m['answerKind'], 'unknown');
    expect(m['topCardId'], isNull);
  });

  test('🔴 القصُّ إلى آخر maxLines سطراً', () async {
    final f = File('${dir.path}/l.jsonl');
    final log =
        AssistantQuestionLog(file: () async => f, maxLines: 5, trimEvery: 1);
    for (var i = 0; i < 12; i++) {
      await log.append(entry(i));
    }
    final lines = f.readAsLinesSync();
    expect(lines.length, 5);
    expect((jsonDecode(lines.last) as Map)['question'], 'q11');
    expect((jsonDecode(lines.first) as Map)['question'], 'q7');
  });

  test('فشلُ الكتابة لا يرمي', () async {
    final log = AssistantQuestionLog(
        file: () async => File('${dir.path}/no/such/dir/x.jsonl'));
    await log.append(entry(1)); // لا استثناء
  });

  test('أنواعُ الجواب', () {
    expect(
        assistantAnswerKindOf(const AssistantAnswer(text: 't', outOfScope: true)),
        AssistantAnswerKind.outOfScope);
    expect(
        assistantAnswerKindOf(
            const AssistantAnswer(text: 't', missingPermission: 'x')),
        AssistantAnswerKind.needsPermission);
    expect(assistantAnswerKindOf(const AssistantAnswer(text: 't')),
        AssistantAnswerKind.answer);
  });
}
