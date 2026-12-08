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
import 'assistant_chat_panel.dart';
import 'assistant_state.dart';

/// يحوّل `screenRef` (اسمُ `ScreenId`) إلى تنقّلٍ عبر [navigate] (دالّةُ الهيكل
/// `onNavigate` التي ترفض أصلاً ما لا يملكه المستخدم). يرجع: هل عُرف المعرّف؟
bool openAssistantScreenRef(String screenRef, void Function(int) navigate) {
  for (final id in ScreenId.values) {
    if (id.name == screenRef) {
      navigate(id.navigationIndex);
      return true;
    }
  }
  return false;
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
          Expanded(child: widget.child),
          if (available && open)
            SizedBox(
              width: kAssistantPanelWidth,
              child: AssistantChatPanel(
                onOpenScreen: (r) => openAssistantScreenRef(r, widget.onNavigate),
              ),
            ),
        ],
      ),
    );
  }
}

/// زرُّ المساعد في رأس الهيكل (شريط التابات). يختفي إن لم يكن المساعدُ متاحاً.
class AssistantHeaderButton extends ConsumerWidget {
  const AssistantHeaderButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(assistantAvailableProvider)) return const SizedBox.shrink();
    final open = ref.watch(assistantPanelOpenProvider);
    return IconButton(
      key: const Key('assistant_header_button'),
      onPressed: () => ref.read(assistantPanelOpenProvider.notifier).toggle(),
      tooltip: tr('المساعد الذكي (Ctrl+Shift+A)'),
      isSelected: open,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      icon: const Icon(PhosphorIconsBold.sparkle, size: 18),
      selectedIcon: const Icon(PhosphorIconsFill.sparkle, size: 18),
    );
  }
}
