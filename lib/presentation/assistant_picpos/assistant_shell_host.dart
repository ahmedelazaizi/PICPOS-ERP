// تركيبُ المساعد في الهيكل (خ-1 وخ-2): حاضنةٌ تلفّ منطقةَ المحتوى، وزرٌّ لشريط
// التابات. كلُّ المنطق هنا؛ والهيكلُ يحمل أسطراً قليلةً تستدعي هذين الودجتَين.
//
// * الحاضنةُ تنشر معرّفَ الشاشة النشطة (خ-1)، وتعرض اللوحةَ الجانبيّةَ عند
//   فتحها، وتربط الاختصارَ Ctrl+Shift+A (لا يتعارض مع F2/F5/F9/Ctrl+S/Ctrl+P/
//   Ctrl+K القائمة).
// * غيرُ المتاح (مفتاحٌ مطفأ أو دورٌ غيرُ مخوَّل) ⇒ لا لوحةَ ولا اختصار، وتُغلَق
//   اللوحةُ إن كانت مفتوحة؛ وموضعُ [child] في الشجرة لا يتغيّر.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_assistant/picpos_assistant.dart' show AssistantAction;

import '../../core/i18n/tr.dart';
import '../../data/providers/auth_providers.dart';
import '../providers/pending_picpos_report.dart';
import '../providers/pending_screen_prefill.dart';
import 'assistant_action_support.dart';
import 'assistant_chat_panel.dart';
import 'assistant_fab.dart';
import 'assistant_screen_access.dart';
import 'assistant_state.dart';

export 'assistant_screen_access.dart' show assistantScreenIdFor;

/// يحوّل `screenRef` (اسمُ `ScreenId`) إلى تنقّلٍ عبر [navigate] (دالّةُ الهيكل
/// `onNavigate`). [isAllowed]: حراسةُ الظهور (شاشةٌ لا يملكها المستخدمُ ⇒ لا
/// تُفتح). يرجع: هل فُتحت؟ (معرّفٌ مجهولٌ أو غيرُ مسموحٍ ⇒ `false`.)
bool openAssistantScreenRef(
  String screenRef,
  void Function(int) navigate, {
  bool Function(int screenIndex)? isAllowed,
}) {
  final id = assistantScreenIdFor(screenRef);
  if (id == null) return false;
  if (isAllowed != null && !isAllowed(id.navigationIndex)) return false;
  navigate(id.navigationIndex);
  return true;
}

class AssistantShellHost extends ConsumerStatefulWidget {
  const AssistantShellHost({
    super.key,
    required this.currentIndex,
    required this.onNavigate,
    required this.child,
  });

  /// فهرسُ الشاشة النشطة (`_tabs.active`).
  final int currentIndex;

  /// دالّةُ تنقّلِ الهيكل (تتجاهل ما لا يُسمَح به).
  final void Function(int screenIndex) onNavigate;
  final Widget child;

  @override
  ConsumerState<AssistantShellHost> createState() => _AssistantShellHostState();
}

class _AssistantShellHostState extends ConsumerState<AssistantShellHost> {
  @override
  void initState() {
    super.initState();
    _publish();
  }

  @override
  void didUpdateWidget(covariant AssistantShellHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) _publish();
  }

  /// النشرُ خارجَ البناء (لا كتابةَ لمزوّدٍ أثناء `build`).
  void _publish() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(activeScreenIdProvider.notifier)
          .setFromIndex(widget.currentIndex);
    });
  }

  /// «افتح الشاشة»: يفتحها إن كانت مسموحةً، وإلا يُظهر السببَ (لا صمت).
  Future<void> _openScreen(String screenRef) async {
    await _guardedOpen(screenRef);
  }

  /// «افتح كشف حساب …» (توجيهٌ عميق). النوعُ (ب) = مدخلٌ في مركز التقارير
  /// (`reportId` غيرُ فارغ): تنقّلٌ إلى `reports` **ثمّ** طلبُ المدخل بتعبئته
  /// (كما `_openReport` في الهيكل: الطلبُ قبل التنقّل كان يُمسَح بـ`popUntil`
  /// قبل أن يُرى). والنوعُ (أ) = شاشةٌ لها `ScreenId` (القوائم المالية، ميزان
  /// المراجعة، دفتر الأستاذ) وفي الإجراء ما يُعبَّأ: تنقّلٌ **ثمّ**
  /// `pendingScreenPrefill`. وما لا تعبئةَ فيه ⇒ المسارُ القائمُ كما هو.
  Future<void> _openAction(AssistantAction action) async {
    final category = action.reportCategoryId;
    final isReport = assistantActionIsReportEntry(action) && category != null;
    final prefill = ScreenPrefill.fromAction(action);
    if (!isReport && prefill.isEmpty) {
      await _guardedOpen(action.screenRef);
      return;
    }
    final notice = ref.read(assistantNavNoticeProvider.notifier)..clear();
    // صلاحيةُ المدخل/الشاشة **بلا موافقة مدير**: `_consumePending` يستدعي
    // `ensurePermission` الذي قد يسأل كلمةَ مسؤولٍ لم يقصدها المستخدم.
    var perms = const <String>[];
    try {
      perms = await ref.read(currentUserPermissionsProvider.future);
    } catch (_) {}
    if (!mounted) return;
    final block = assistantActionBlockMessage(action, perms);
    if (block != null) {
      notice.show(block);
      return;
    }
    if (!await _guardedOpen(action.screenRef, clearNotice: false)) return;
    if (isReport) {
      // ⚠️ **الطلبُ بعد انتهاء إطار التنقّل لا قبلَه** (DEFECT-312): تابُ
      // التقارير المبنيُّ في الخلف يفتح المستمِعُ فيه الكشفَ في الحال، ثمّ يأتي
      // `popUntil` الذي يسجّله `AppShell.didUpdateWidget` بعد الإطار فيمسحه —
      // فيبقى المستخدمُ على «مركز التقارير» والإشعارُ يقول «فُتح».
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      pendingPicposReport.request(
        categoryId: category,
        reportId: action.reportId,
        prefill: prefill,
      );
    } else {
      final id = assistantScreenIdFor(action.screenRef);
      if (id != null) pendingScreenPrefill.request(id, prefill);
    }
    notice.show(assistantOpenedNotice(action));
  }

  /// يفتح [screenRef] إن كانت مسموحةً (يُظهر السببَ المميَّز وإلا) ويرجع: هل فُتحت؟
  Future<bool> _guardedOpen(String screenRef, {bool clearNotice = true}) async {
    final notice = ref.read(assistantNavNoticeProvider.notifier);
    if (clearNotice) notice.clear();
    final package = ref.read(assistantPackageScreensProvider);
    // تعذّر حسابُ قائمة المسموح ⇒ يُترَك الحكمُ لحارس التنقّل نفسِه (يتجاهل
    // غيرَ المسموح أيضاً).
    List<int>? allowed;
    try {
      allowed = await ref.read(userAllowedScreensProvider.future);
    } catch (_) {}
    if (!mounted) return false;
    // السببُ يُفرَّق: خارجَ الباقة (لا تنفع الصلاحية) أو تنقصه صلاحية.
    final denial = assistantDenialMessage(screenRef,
        packageScreens: package, allowedIndexes: allowed);
    if (denial != null) {
      notice.show(denial);
      return false;
    }
    final opened = openAssistantScreenRef(
      screenRef,
      widget.onNavigate,
      isAllowed: allowed == null ? null : allowed.contains,
    );
    if (!opened) notice.show(tr('تعذّر فتح هذه الشاشة.'));
    return opened;
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(assistantAvailableProvider);
    final open = ref.watch(assistantPanelOpenProvider);
    final package = ref.watch(assistantPackageScreensProvider);
    final perms =
        ref.watch(currentUserPermissionsProvider).value ?? const <String>[];
    if (!available && open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(assistantPanelOpenProvider.notifier).close();
      });
    }
    // ⚠️ **البنيةُ ثابتةٌ في الحالتين** (Shortcuts > Row > Expanded > child):
    // تبدّلُها عند تفعيل المساعد وسطَ الجلسة كان سيهدم الشاشاتِ المفتوحة
    // (الـNavigator والسلّة) ويُعيد بناءَها.
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        if (available)
          const SingleActivator(LogicalKeyboardKey.keyA,
                  control: true, shift: true):
              () => ref.read(assistantPanelOpenProvider.notifier).toggle(),
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Stack ثابتٌ في كلّ الحالات (لا يتبدّل موضعُ [child] في الشجرة).
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                widget.child,
                // الزرُّ لا يظهر في شاشات السلّة (kAssistantFabHiddenScreens)؛ والاختصارُ باقٍ.
                if (available &&
                    !open &&
                    !assistantFabHiddenFor(widget.currentIndex))
                  const AssistantFloatingEntry(),
              ],
            ),
          ),
          if (available && open)
            SizedBox(
              width: kAssistantPanelWidth,
              child: AssistantChatPanel(
                onOpenScreen: _openScreen,
                canOpenScreen: (r) => assistantShowsOpenButton(r, package),
                onOpenAction: _openAction,
                actionBlockMessage: (a) => assistantActionBlockMessage(a, perms),
              ),
            ),
        ],
      ),
    );
  }
}
