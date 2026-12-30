// وصلُ محرّك المساعد المحلّيّ بقاعدة المعرفة (د-5).
//
// * الفهرسُ يُحمَّل **عند أوّل سؤالٍ فقط** ثمّ يُخزَّن: لا تحميلَ عند الإقلاع
//   ولا للمساعد المعطَّل (فالمعطَّل لا يبلغ المحرّكَ أصلاً).
// * فشلُ التحميل ⇒ [AssistantKbLoadException] (حالةُ خطأٍ واضحةٌ في اللوحة)،
//   ولا يُخزَّن الفشلُ: السؤالُ التالي يعيد المحاولة.
// * لا شبكةَ ولا بياناتِ شركة: الأصلُ المحزومُ وحدَه.
import 'dart:isolate';

import 'package:picpos_assistant/picpos_assistant.dart';

import '../../core/edition/effective_edition.dart';

/// تعذّر تحميل قاعدة المعرفة (ملفٌّ ناقص/تالف/فشلُ قراءة الأصل).
class AssistantKbLoadException implements Exception {
  AssistantKbLoadException(this.cause);
  final Object cause;

  @override
  String toString() => 'AssistantKbLoadException: $cause';
}

/// يحلّل `kb.json` ويبني المحرّكَ (دالّةٌ عليا لتصلح لـ`Isolate.run`).
///
/// [lite] يُحسب قبل دخول الـisolate: حالةُ الإصدار الساكنةُ لا تنتقل إليه.
LocalRetrievalEngine buildKbEngine(String text, {bool? lite}) =>
    LocalRetrievalEngine(KbIndex.parse(
        lite ?? EffectiveEdition.isLite ? liteKbText(text) : text));

/// الافتراضيّ: التحليلُ وبناءُ المحرّك (~0.2ث مقيسة في وضع التصحيح) **خارجَ خيط
/// الواجهة**. المحرّكُ قابلٌ للإرسال بين الـisolates (مقيس).
typedef KbEngineBuilder = Future<LocalRetrievalEngine> Function(String text);

Future<LocalRetrievalEngine> buildKbEngineInIsolate(String text) {
  final lite = EffectiveEdition.isLite;
  return Isolate.run(() => buildKbEngine(text, lite: lite));
}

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

// ── «لايت»: قاعدةُ المعرفة بلا بطاقات المحاسبة ─────────────────────────────
//
// تُحذف البطاقةُ إن كانت شاشتُها محاسبيّة، أو كانت لغرضٍ في ربط الحسابات، أو
// لصلاحيةٍ محاسبيّة، أو كان عنوانُها عن قيدٍ أو قائمةٍ ماليّة. ثم يُحذف ما يشير
// إلى محذوف، كي يبقى الفهرسُ صحيحاً. والتوقيعُ يبقى مع بطاقته. «الكاملة» لا
// تمرّ من هنا.

/// شاشاتُ المحاسبة بأسمائها في البطاقات (`ScreenId.name`).
const Set<String> kAccountingKbScreens = {
  'accountMapping', 'bankReconciliation', 'chartOfAccounts', 'costCenters', //
  'financialIndicators', 'financialStatements', 'fiscalYear',
  'fixedAssets', 'fixedAssetsDepreciation', 'fixedAssetsDisposals',
  'generalLedger', 'journalEntries', 'journalTemplates', 'journalVoucher',
  'trialBalance',
};

final RegExp _title = RegExp(
  'مركز التكلفة|مراكز التكلفة|دليل الحسابات|الأستاذ|القيد|القيود|قيد |قيود '
  '|ميزان المراجعة|القوائم المالية|السنة المالية|سنة مالية'
  '|الفترة المحاسبية|فترة محاسبية|إقفال الفترة|فترة مقفلة|حساب غير مربوط'
  '|حساب فروق|إقفال الشهر',
);

bool _isAccounting(KbCard c) =>
    c.id.startsWith('purpose.') ||
    kAccountingKbScreens.contains(c.screenRef) ||
    kAccountingKbScreens.contains(c.action?.screenRef) ||
    c.id.startsWith('perm.accounting_') ||
    c.id.startsWith('perm.assets_') ||
    c.id == 'perm.inventory_reclassify' ||
    _title.hasMatch(c.title);

/// نصُّ `kb.json` بلا بطاقات المحاسبة، ببصمةٍ محسوبةٍ من جديد.
String liteKbText(String text) {
  var kept = [
    for (final c in KbIndex.parse(text).cards)
      if (!_isAccounting(c)) c,
  ];
  for (var before = -1; before != kept.length;) {
    before = kept.length;
    final ids = {for (final c in kept) c.id};
    final screens = {
      for (final c in kept)
        if (c.kind == KbKind.screen) c.screenRef,
    };
    bool known(String? screen, String? permission) =>
        (screen == null || screens.contains(screen)) &&
        (permission == null || ids.contains('perm.$permission'));
    kept = [
      for (final c in kept)
        if (known(c.screenRef, c.requiresPermission) &&
            known(c.action?.screenRef, c.action?.requiresPermission))
          c,
    ];
  }
  return encodeKb(kept);
}