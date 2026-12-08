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
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/navigation/screen_id.dart';
import '../../data/providers/auth_providers.dart';
import 'assistant_answer_view.dart' show kAssistantMinTarget;
import 'assistant_chat_panel.dart';
import 'assistant_state.dart';

/// يحوّل `screenRef` إلى `ScreenId` (الاسمُ نفسُه)، أو `null` إن لم يُعرَف.
ScreenId? assistantScreenIdFor(String screenRef) {
  for (final id in ScreenId.values) {
    if (id.name == screenRef) return id;
  }
  return null;
}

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
    final notice = ref.read(assistantNavNoticeProvider.notifier)..clear();
    final id = assistantScreenIdFor(screenRef);
    if (id == null) {
      notice.show(tr('تعذّر فتح هذه الشاشة.'));
      return;
    }
    // تعذّر حسابُ قائمة المسموح ⇒ يُترَك الحكمُ لحارس التنقّل نفسِه (يتجاهل
    // غيرَ المسموح أيضاً).
    List<int>? allowed;
    try {
      allowed = await ref.read(userAllowedScreensProvider.future);
    } catch (_) {}
    if (!mounted) return;
    final opened = openAssistantScreenRef(
      screenRef,
      widget.onNavigate,
      isAllowed: allowed == null ? null : allowed.contains,
    );
    if (!opened) notice.show(tr('هذه الشاشة ليست متاحة لك.'));
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(assistantAvailableProvider);
    final open = ref.watch(assistantPanelOpenProvider);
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
                if (available && !open)
                  const PositionedDirectional(
                    end: 12,
                    bottom: 12,
                    child: AssistantEntryButton(),
                  ),
              ],
            ),
          ),
          if (available && open)
            SizedBox(
              width: kAssistantPanelWidth,
              child: AssistantChatPanel(onOpenScreen: _openScreen),
            ),
        ],
      ),
    );
  }
}

/// مدخلُ المساعد: زرٌّ عائمٌ **48×48** في زاوية منطقة المحتوى (DEFECT-261/262).
///
/// كان زرُّ شريط التابات 34×34 لأنّ الشريط ثابتُ الارتفاع 38؛ ومنطقةُ اللمس لا
/// تتجاوز حدَّ أبيها (اختبارُ الإصابة في Flutter)، فلا طريقَ إلى ≥48 داخله دون
/// تغيير ارتفاعه. فنُقل المدخلُ إلى هنا، وهو يظهر أيضاً والشريطُ مخفيّ. يظهر
/// فقط حين المساعدُ متاحٌ واللوحةُ مغلقة (يملك زرَّ إغلاقٍ خاصاً بها).
class AssistantEntryButton extends ConsumerWidget {
  const AssistantEntryButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tr('المساعد الذكي (Ctrl+Shift+A)'),
      child: Material(
        key: const Key('assistant_entry_button'),
        type: MaterialType.circle,
        color: scheme.primary,
        elevation: 4,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => ref.read(assistantPanelOpenProvider.notifier).open(),
          child: SizedBox(
            width: kAssistantMinTarget,
            height: kAssistantMinTarget,
            child: Icon(PhosphorIconsFill.sparkle,
                size: 22, color: scheme.onPrimary),
          ),
        ),
      ),
    );
  }
}
