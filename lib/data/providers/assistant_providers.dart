import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_assistant/picpos_assistant.dart';

import '../../core/config/assistant_gate.dart';
import '../../services/assistant/assistant_kb_engine.dart';
import '../../services/assistant/assistant_question_log.dart';
import '../../services/assistant/assistant_settings_service.dart';
import 'providers.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ASSISTANT PROVIDERS — مزوّدات المساعد الذكي (المرحلة 1 · د-4)
// ═══════════════════════════════════════════════════════════════════════════

/// أصلُ قاعدة المعرفة (مُولَّد، لا يُعدَّل يدوياً).
const String kAssistantKbAsset = 'assets/assistant/kb.json';

/// الطريقُ المشروع الوحيدُ لكتابة مفاتيح المساعد (مدير النظام).
final assistantSettingsServiceProvider =
    Provider<AssistantSettingsService>((ref) {
  return AssistantSettingsService(ref.watch(databaseProvider));
});

/// حكمُ المفاتيح الثلاثة. الفشلُ ⇒ مطفأ (لا يرمي). يُبطَل بعد كلّ كتابة.
final assistantSettingsProvider = FutureProvider<AssistantSettings>((ref) {
  final db = ref.watch(databaseProvider);
  return readAssistantSettings(db.getSettingValue);
});

/// سجلُّ الأسئلة المحلّيّ (يُستعمَل فقط حين `logEffective`).
final assistantQuestionLogProvider =
    Provider<AssistantQuestionLog>((ref) => AssistantQuestionLog());

/// مصدرُ نصِّ قاعدة المعرفة: الأصلُ المحزوم. يُستبدَل في الاختبارات (عدّاد/فشل).
final assistantKbSourceProvider = Provider<Future<String> Function()>(
  (ref) => () => rootBundle.loadString(kAssistantKbAsset),
);

/// بانيَ المحرّك من النصّ: الافتراضيّ خارجَ خيط الواجهة (isolate). يُستبدَل في
/// الاختبارات ببناءٍ متزامن (الـisolate الحقيقيّ لا يعمل داخل ساعة الاختبار).
final assistantKbEngineBuilderProvider =
    Provider<KbEngineBuilder>((ref) => buildKbEngineInIsolate);

/// محرّكُ الاسترجاع بفهرسه (`engine.index`): يُحمَّل ويُحلَّل **مرةً واحدة**
/// ويُخزَّن، ولا يُقرأ إلا عند أوّل سؤال. الفشلُ يُبطَل ليُعاد في السؤال التالي.
final assistantKbEngineLoadProvider =
    FutureProvider<LocalRetrievalEngine>((ref) async {
  final text = await ref.read(assistantKbSourceProvider)();
  return ref.read(assistantKbEngineBuilderProvider)(text);
});

/// فهرسُ قاعدة المعرفة المحمَّل (للعرض/الاختبار).
final assistantKbIndexProvider = FutureProvider<KbIndex>((ref) async {
  return (await ref.watch(assistantKbEngineLoadProvider.future)).index;
});

/// محرّكُ المساعد: [LocalRetrievalEngine] يُحمَّل عند أوّل سؤال فقط.
///
/// ⚠️ لا يُقرأ هذا المزوّدُ إلا عند إرسال أوّل سؤال: المساعدُ المعطَّل لا
/// ينشئ محرّكاً أبداً (ولا يحمّل شيئاً: إنشاؤه نفسُه لا يحمّل).
final assistantEngineProvider = Provider<AssistantEngine>((ref) {
  return LazyKbEngine(() async {
    try {
      return await ref.read(assistantKbEngineLoadProvider.future);
    } catch (_) {
      ref.invalidate(assistantKbEngineLoadProvider);
      rethrow;
    }
  });
});
