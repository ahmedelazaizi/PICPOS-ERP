// حالةُ المساعد الذكي في الواجهة: الظهور، فتحُ اللوحة، الشاشةُ النشطة، المحادثة.
//
// ═══ مَن يرى الزرّ (قرار د-4) ═══
//
// المساعدُ لـ**المدير والمحاسب فقط** (توضيح المالك). والصلاحيةُ الفعليّة
// `assistant_access` مؤجَّلةٌ لمصفوفة توحيد الرموز، فلا رمزَ جديدَ هنا. إلى
// ذلك: يظهر لمن **(أ)** مديرُ نظام (`hasSystemAdminBypass`، المرجعُ الوحيد
// لتعريفه) **أو (ب)** يملك `reports_view` — يملكه المحاسبُ والمدير المالي
// والمحاسبُ المتقدّم ومديرُ الفرع، ولا يملكه الكاشير ولا أدوارُ المخزن.
// ويختفي للجميع ولو مديرَ نظام إن كان المفتاحُ الرئيسيّ مطفأً.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_assistant/picpos_assistant.dart';

import '../../core/config/app_config.dart';
import '../../core/i18n/tr.dart';
import '../../core/navigation/screen_id.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/providers/assistant_providers.dart';
import '../../data/providers/auth_providers.dart';
import '../../services/assistant/assistant_kb_engine.dart';
import '../../services/assistant/assistant_question_log.dart';

/// هل يُعرَض المساعدُ للمستخدم الحاليّ؟ (المفتاحُ الرئيسيّ + الدور).
///
/// أثناء تحميل الإعدادات ⇒ `false` (لا وميضَ زرٍّ يختفي).
final assistantAvailableProvider = Provider<bool>((ref) {
  final settings = ref.watch(assistantSettingsProvider).value;
  if (settings == null || !settings.enabled) return false;
  final auth = ref.watch(authProvider);
  if (!auth.isAuthenticated) return false;
  if (auth.hasSystemAdminBypass) return true;
  final perms =
      ref.watch(currentUserPermissionsProvider).value ?? const <String>[];
  return perms.contains(PermissionCodes.reportsView);
});

/// شاشاتُ الباقة الحاليّة (`AppConfig.allowedScreenIds`): نطاقُ الباقة يسبق
/// الصلاحيةَ، فشاشةٌ خارجَه لا يفتحها حتى مديرُ النظام. يُستبدَل في الاختبار.
final assistantPackageScreensProvider = Provider<Set<ScreenId>>(
    (ref) => AppConfig.allowedScreenIds.toSet());

/// أسماءُ `ScreenId` لفهارس الشاشات المسموحة (`userAllowedScreensProvider`)؛
/// فهرسٌ مجهولٌ يُتجاهَل.
Set<String> assistantScreenRefsFor(Iterable<int> allowedIndexes) => {
      for (final i in allowedIndexes)
        if (ScreenId.fromIndex(i) != null) ScreenId.fromIndex(i)!.name,
    };

/// معرّفُ الشاشة النشطة (خ-1) — للقراءة فقط من المساعد؛ يكتبه هيكلُ التطبيق.
final activeScreenIdProvider =
    NotifierProvider<ActiveScreenIdNotifier, String?>(
        ActiveScreenIdNotifier.new);

class ActiveScreenIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// يترجم فهرسَ الشاشة النشطة إلى اسم `ScreenId` (نفسُ معرّفاتِ `screenRef`).
  void setFromIndex(int? navigationIndex) {
    state = navigationIndex == null
        ? null
        : ScreenId.fromIndex(navigationIndex)?.name;
  }
}

/// هل اللوحةُ الجانبيّةُ مفتوحة؟
final assistantPanelOpenProvider =
    NotifierProvider<AssistantPanelOpenNotifier, bool>(
        AssistantPanelOpenNotifier.new);

class AssistantPanelOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
  void open() => state = true;
  void close() => state = false;
}

/// رسالةٌ في المحادثة: سؤالُ المستخدم أو جوابُ المساعد.
class AssistantChatMessage {
  const AssistantChatMessage.user(this.text)
      : fromUser = true,
        isError = false,
        question = null,
        answer = null;
  const AssistantChatMessage.assistant(AssistantAnswer this.answer,
      {this.question})
      : fromUser = false,
        isError = false,
        text = '';

  /// خطأٌ بلغة المستخدم (مثل تعذّر تحميل قاعدة المعرفة): ليس جواباً ولا يُسجَّل.
  const AssistantChatMessage.error(this.text)
      : fromUser = false,
        isError = true,
        question = null,
        answer = null;

  final bool fromUser;
  final bool isError;
  final String text;
  final AssistantAnswer? answer;

  /// السؤال الذي أنتج هذا الجواب (لإعادته مع بديلٍ مثبَّت في «ربما تقصد»).
  final String? question;
}

class AssistantChatState {
  const AssistantChatState({
    this.messages = const <AssistantChatMessage>[],
    this.busy = false,
  });

  final List<AssistantChatMessage> messages;

  /// «جارٍ البحث…»
  final bool busy;
}

/// مهلةُ الجواب: المساعدُ لا يُعلِّق الواجهةَ (ق-12).
const Duration kAssistantAnswerTimeout = Duration(seconds: 20);

final assistantChatProvider =
    NotifierProvider<AssistantChatNotifier, AssistantChatState>(
        AssistantChatNotifier.new);

class AssistantChatNotifier extends Notifier<AssistantChatState> {
  @override
  AssistantChatState build() => const AssistantChatState();

  void clear() {
    ref.read(assistantNavNoticeProvider.notifier).clear();
    state = const AssistantChatState();
  }

  /// يرسل [question]. **لا يُنشئ المحرّكَ** (لا يقرأ `assistantEngineProvider`)
  /// ما لم يكن المساعدُ متاحاً للمستخدم، فالمعطَّلُ لا يبلغ المحرّك أبداً.
  ///
  /// [pinnedCardId] (اختيار بديلٍ من «ربما تقصد»): يُعاد [question] الأصليّ مع
  /// تثبيت البطاقة؛ تظهر في المحادثة [shownAs] (عنوانُها) سؤالاً للمستخدم.
  Future<void> send(String question,
      {String? pinnedCardId, String? shownAs}) async {
    final q = question.trim();
    if (q.isEmpty || state.busy) return;
    if (!ref.read(assistantAvailableProvider)) return;
    state = AssistantChatState(
      messages: [
        ...state.messages,
        AssistantChatMessage.user(pinnedCardId == null ? q : (shownAs ?? q)),
      ],
      busy: true,
    );
    ref.read(assistantNavNoticeProvider.notifier).clear();
    AssistantChatMessage reply;
    try {
      // `currentUserPermissionsProvider` غيرُ `autoDispose`: القراءةُ بـ`.future`
      // آمنة. وفشلُها لا يمنع السؤال (الصلاحياتُ سياقٌ للشرح لا بوّابة).
      // مدير النظام: المزوّدُ نفسُه يعطيه كلَّ الرموز غير الحرجة (لا اختراع).
      var perms = const <String>[];
      try {
        perms = await ref.read(currentUserPermissionsProvider.future);
      } catch (_) {}
      // الشاشاتُ التي يفتحها المستخدمُ فعلاً (نطاقُ الباقة + الصلاحية): ما
      // خارجَها لا يُعرَض له إجراءٌ إليه. تعذّر حسابُها ⇒ `null` (بلا قيد؛ حارسُ
      // التنقّل يحكم عند الفتح).
      final screenRefs = await _availableScreenRefs();
      // لا بياناتِ شركة في السياق أبداً: الشاشةُ والصلاحياتُ فقط. اللهجةُ
      // الفصحى والوضعُ المحلّيّ في د-5 (اللهجةُ المختارة تأتي في د-6).
      final context = AssistantContext(
        currentScreenId: ref.read(activeScreenIdProvider),
        userPermissions: perms.toSet(),
        dialect: AssistantDialect.fusha,
        mode: AssistantMode.localOnly,
        pinnedCardId: pinnedCardId,
        now: DateTime.now(),
        availableScreenRefs: screenRefs,
      );
      final answer = await ref
          .read(assistantEngineProvider)
          .ask(q, context)
          .timeout(kAssistantAnswerTimeout);
      reply = AssistantChatMessage.assistant(answer, question: q);
      _logQuestion(q, context, answer);
    } on AssistantKbLoadException {
      reply = AssistantChatMessage.error(
        tr('تعذّر تحميل قاعدة المعرفة. أعد المحاولة بعد قليل، وإن استمرّ الخطأ فتواصل مع الدعم.'),
      );
    } catch (_) {
      reply = AssistantChatMessage.assistant(AssistantAnswer.unknown(
        hint: tr('تعذّر الحصول على جواب الآن. جرّب مرةً أخرى أو راجع الشاشة المعنية أو الدعم.'),
      ));
    }
    state = AssistantChatState(messages: [...state.messages, reply]);
  }

  /// ما يفتحه المستخدمُ فعلاً من الشاشات، أو `null` (بلا قيد) إن لم يكن جاهزاً.
  ///
  /// ⚠️ **لا يُنتظَر حسابُه طويلاً**: المزوّدُ يقرأ القاعدةَ ويحمّله الهيكلُ أصلاً
  /// للتنقّل، فهو جاهزٌ عملياً. وسباقٌ بمؤقّتٍ صفريٍّ يحمي السؤالَ من تعلّقه
  /// على حسابٍ لم يكتمل — والفشلُ آمن: حارسُ الفتح يحكم عند النقر.
  Future<Set<String>?> _availableScreenRefs() async {
    try {
      final allowed = await Future.any<List<int>?>([
        ref.read(userAllowedScreensProvider.future),
        Future<List<int>?>.delayed(Duration.zero),
      ]);
      return allowed == null ? null : assistantScreenRefsFor(allowed);
    } catch (_) {
      return null;
    }
  }

  /// سجلُّ الأسئلة المحلّيّ: فقط إن كان المفتاحُ فعّالاً (الافتراضيّ مطفأ).
  void _logQuestion(String q, AssistantContext c, AssistantAnswer a) {
    final settings = ref.read(assistantSettingsProvider).value;
    if (settings == null || !settings.logEffective) return;
    final entry = buildAssistantLogEntry(
      now: DateTime.now(),
      question: q,
      context: c,
      answer: a,
    );
    unawaited(ref.read(assistantQuestionLogProvider).append(entry));
  }
}

/// ملاحظةُ التنقّل («ليست ضمن باقتك» / «تحتاج صلاحية») تحت المحادثة؛ تُمسَح بالسؤال
/// التالي أو بمحادثةٍ جديدة.
final assistantNavNoticeProvider =
    NotifierProvider<AssistantNavNoticeNotifier, String?>(
        AssistantNavNoticeNotifier.new);

class AssistantNavNoticeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String message) => state = message;
  void clear() => state = null;
}
