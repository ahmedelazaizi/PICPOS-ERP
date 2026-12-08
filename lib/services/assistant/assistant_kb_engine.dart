// وصلُ محرّك المساعد المحلّيّ بقاعدة المعرفة (د-5).
//
// * الفهرسُ يُحمَّل **عند أوّل سؤالٍ فقط** ثمّ يُخزَّن: لا تحميلَ عند الإقلاع
//   ولا للمساعد المعطَّل (فالمعطَّل لا يبلغ المحرّكَ أصلاً).
// * فشلُ التحميل ⇒ [AssistantKbLoadException] (حالةُ خطأٍ واضحةٌ في اللوحة)،
//   ولا يُخزَّن الفشلُ: السؤالُ التالي يعيد المحاولة.
// * لا شبكةَ ولا بياناتِ شركة: الأصلُ المحزومُ وحدَه.
import 'dart:isolate';

import 'package:picpos_assistant/picpos_assistant.dart';

/// تعذّر تحميل قاعدة المعرفة (ملفٌّ ناقص/تالف/فشلُ قراءة الأصل).
class AssistantKbLoadException implements Exception {
  AssistantKbLoadException(this.cause);
  final Object cause;

  @override
  String toString() => 'AssistantKbLoadException: $cause';
}

/// يحلّل `kb.json` ويبني المحرّكَ (دالّةٌ عليا لتصلح لـ`Isolate.run`).
LocalRetrievalEngine buildKbEngine(String text) =>
    LocalRetrievalEngine(KbIndex.parse(text));

/// الافتراضيّ: التحليلُ وبناءُ المحرّك (~0.2ث مقيسة في وضع التصحيح) **خارجَ خيط
/// الواجهة**. المحرّكُ قابلٌ للإرسال بين الـisolates (مقيس).
typedef KbEngineBuilder = Future<LocalRetrievalEngine> Function(String text);

Future<LocalRetrievalEngine> buildKbEngineInIsolate(String text) =>
    Isolate.run(() => buildKbEngine(text));

/// محرّكٌ كسولٌ: يحمّل [LocalRetrievalEngine] عند أوّل `ask` ويحتفظ به.
class LazyKbEngine implements AssistantEngine {
  LazyKbEngine(this._load);

  final Future<LocalRetrievalEngine> Function() _load;
  Future<LocalRetrievalEngine>? _engine;

  /// هل بُني المحرّكُ؟ (للاختبار.)
  bool get isLoaded => _engine != null;

  @override
  Future<AssistantAnswer> ask(String question, AssistantContext context) async {
    final future = _engine ??= _build();
    final LocalRetrievalEngine engine;
    try {
      engine = await future;
    } on AssistantKbLoadException {
      _engine = null; // لا يُخزَّن الفشل
      rethrow;
    }
    return engine.ask(question, context);
  }

  Future<LocalRetrievalEngine> _build() async {
    try {
      return await _load();
    } catch (e) {
      throw AssistantKbLoadException(e);
    }
  }
}
