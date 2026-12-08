import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

void main() {
  test('unknown answer is explicit and carries no citation', () {
    const a = AssistantAnswer.unknown();
    expect(a.isUnknown, isTrue);
    expect(a.citations, isEmpty);
    expect(a.confidence, 0);
  });

  test('fake engine records questions and matches by keyword', () async {
    final e = FakeAssistantEngine(
      answers: {'إقفال': FakeAssistantEngine.sample()},
    );
    final hit = await e.ask('كيف أعمل إقفال الشهر', const AssistantContext());
    final miss = await e.ask('سؤال آخر', const AssistantContext());
    expect(hit.isUnknown, isFalse);
    expect(hit.citations.single.cardId, 'proc.close_month');
    expect(miss.isUnknown, isTrue);
    expect(e.asked, hasLength(2));
  });

  test('default context is local-only Fusha with no permissions', () {
    const c = AssistantContext();
    expect(c.mode, AssistantMode.localOnly);
    expect(c.dialect, AssistantDialect.fusha);
    expect(c.userPermissions, isEmpty);
  });
}
