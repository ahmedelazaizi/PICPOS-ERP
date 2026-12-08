import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_assistant/picpos_assistant.dart';

import '../../core/config/assistant_gate.dart';
import '../../services/assistant/assistant_settings_service.dart';
import 'providers.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ASSISTANT PROVIDERS — مزوّدات المساعد الذكي (المرحلة 1 · د-4)
// ═══════════════════════════════════════════════════════════════════════════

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

/// محرّكُ المساعد. **د-4: محرّكٌ وهميٌّ فقط** (سؤالٌ يحوي «إقفال» ⇒ جوابٌ
/// نموذجيّ، وغيرُه ⇒ «لا أعرف»). يُبدَّل في د-5 بالمحرّك الحقيقيّ بسطرٍ واحد.
///
/// ⚠️ لا يُقرأ هذا المزوّدُ إلا عند إرسال أوّل سؤال: المساعدُ المعطَّل لا
/// ينشئ محرّكاً أبداً.
final assistantEngineProvider = Provider<AssistantEngine>((ref) {
  return FakeAssistantEngine(
    answers: <String, AssistantAnswer>{
      'إقفال': FakeAssistantEngine.sample(),
    },
  );
});
