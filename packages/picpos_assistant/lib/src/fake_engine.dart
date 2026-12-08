/// محرك وهمي للواجهة والاختبارات (د-4): جوابٌ جاهز بحسب كلمة مفتاحية بسيطة.
/// ليس استرجاعاً حقيقياً (ذاك د-3)؛ لا يُستعمل في الإنتاج.
library;

import 'engine_api.dart';
import 'kb_card.dart';

class FakeAssistantEngine implements AssistantEngine {
  FakeAssistantEngine({this.answers = const <String, AssistantAnswer>{}});

  /// مفتاح = كلمة تُطابَق داخل السؤال (بلا تطبيع)، قيمة = الجواب.
  final Map<String, AssistantAnswer> answers;

  /// الأسئلة المستلمة (للتحقق في اختبارات الواجهة).
  final List<String> asked = <String>[];

  @override
  Future<AssistantAnswer> ask(String question, AssistantContext context) async {
    asked.add(question);
    for (final e in answers.entries) {
      if (question.contains(e.key)) return e.value;
    }
    return const AssistantAnswer.unknown();
  }

  /// جواب جاهز نموذجي لاختبارات العرض.
  static AssistantAnswer sample({
    String text = 'يُقفل الشهر من شاشة «السنوات المالية».',
    KbRisk risk = KbRisk.high,
  }) =>
      AssistantAnswer(
        text: text,
        steps: const <String>['افتح «السنوات المالية».', 'أقفل الأقدم أولاً.'],
        citations: const <AssistantCitation>[
          AssistantCitation(
            cardId: 'proc.close_month',
            title: 'كيف أقفل الشهر المحاسبي؟',
            screenRef: 'fiscalYear',
          ),
        ],
        confidence: 0.9,
        suggestedScreenRef: 'fiscalYear',
        riskLevel: risk,
      );
}
