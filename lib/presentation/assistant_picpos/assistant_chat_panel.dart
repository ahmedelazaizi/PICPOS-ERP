// لوحةُ المحادثة الجانبيّةُ للمساعد الذكي (RTL): فقاعاتٌ، حقلُ كتابة، إرسال،
// حالةُ «جارٍ البحث»، وحالةُ «معطَّل». المرحلةُ 1: إرشادٌ فقط.
//
// ⚠️ **حالةُ المعطَّل لا تنشئ المحرّكَ**: المفتاحُ الرئيسيّ مطفأٌ ⇒ رسالةٌ
// صغيرةٌ ولا حقلَ كتابة، و`AssistantChatNotifier.send` يرفض بلا قراءة المحرّك.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_assistant/picpos_assistant.dart' show AssistantAction;

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../data/providers/assistant_providers.dart';
import 'assistant_answer_view.dart';
import 'assistant_state.dart';

/// عرضُ اللوحة الجانبيّة.
const double kAssistantPanelWidth = 380;

class AssistantChatPanel extends ConsumerStatefulWidget {
  const AssistantChatPanel({
    super.key,
    this.onClose,
    this.onOpenScreen,
    this.canOpenScreen,
    this.onOpenAction,
    this.actionBlockMessage,
  });

  /// يُحقَن من الهيكل: فتحُ إجراءٍ (توجيهٌ عميق) بمرشّحاته. `null` ⇒ كالسابق.
  final void Function(AssistantAction action)? onOpenAction;

  /// سببُ منعِ الإجراء بنقص صلاحيةِ مدخله (`null` ⇒ جاز).
  final String? Function(AssistantAction action)? actionBlockMessage;

  final VoidCallback? onClose;

  /// يُحقَن من الهيكل (التنقّل). `null` ⇒ لا زرَّ «افتح الشاشة».
  final void Function(String screenRef)? onOpenScreen;

  /// يُحقَن من الهيكل: هل يُعرَض زرُّ «افتح الشاشة» لهذا المرجع؟ (`null` ⇒ نعم.)
  final bool Function(String screenRef)? canOpenScreen;

  @override
  ConsumerState<AssistantChatPanel> createState() => _AssistantChatPanelState();
}

class _AssistantChatPanelState extends ConsumerState<AssistantChatPanel> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final q = _input.text;
    if (q.trim().isEmpty) return;
    _input.clear();
    ref.read(assistantChatProvider.notifier).send(q);
  }

  /// اختيارُ بديلٍ من «ربما تقصد»: السؤال الأصليّ نفسُه مع تثبيت البطاقة.
  void _pick(AssistantChatMessage m, String cardId) {
    final alt = m.answer?.alternatives.where((c) => c.cardId == cardId);
    if (alt == null || alt.isEmpty) return;
    ref.read(assistantChatProvider.notifier).send(m.question!,
        pinnedCardId: cardId, shownAs: alt.first.title);
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = ref.watch(assistantSettingsProvider).value?.enabled ?? false;
    final chat = ref.watch(assistantChatProvider);
    ref.listen<AssistantChatState>(assistantChatProvider, (_, _) => _toEnd());

    return Material(
      key: const Key('assistant_panel'),
      color: scheme.surface,
      child: Container(
        width: kAssistantPanelWidth,
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: Theme.of(context).dividerColor),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            Expanded(
              child: !enabled
                  ? _disabledNote(context)
                  : chat.messages.isEmpty && !chat.busy
                      ? _emptyNote(context)
                      : _messages(context, chat),
            ),
            if (enabled) _navNotice(context),
            if (enabled) _composer(context, chat.busy),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsBold.sparkle, size: IconScale.medium, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr('المساعد الذكي'),
                    style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                Text(
                  tr('وضع محلي — إرشاد فقط، لا يقرأ بيانات شركتك'),
                  key: const Key('assistant_mode_note'),
                  style: text.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('assistant_clear_btn'),
            constraints: const BoxConstraints(
                minWidth: kAssistantMinTarget, minHeight: kAssistantMinTarget),
            tooltip: tr('محادثة جديدة'),
            onPressed: () => ref.read(assistantChatProvider.notifier).clear(),
            icon: const Icon(PhosphorIconsBold.broom, size: IconScale.medium),
          ),
          IconButton(
            key: const Key('assistant_close_btn'),
            constraints: const BoxConstraints(
                minWidth: kAssistantMinTarget, minHeight: kAssistantMinTarget),
            tooltip: tr('إغلاق'),
            onPressed: widget.onClose ??
                () => ref.read(assistantPanelOpenProvider.notifier).close(),
            icon: const Icon(PhosphorIconsBold.x, size: IconScale.medium),
          ),
        ],
      ),
    );
  }

  Widget _disabledNote(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: Text(
          tr('المساعد الذكي معطَّل في هذه الشركة. يفعّله مدير النظام من الإعدادات.'),
          key: const Key('assistant_disabled_note'),
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
        ),
      ),
    );
  }

  Widget _emptyNote(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: Text(
          tr('اسأل عن طريقة العمل في النظام، مثل: كيف أقفل الشهر؟'),
          key: const Key('assistant_empty_note'),
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
        ),
      ),
    );
  }

  Widget _messages(BuildContext context, AssistantChatState chat) {
    return ListView(
      key: const Key('assistant_messages'),
      controller: _scroll,
      padding: const EdgeInsets.all(12),
      children: [
        for (final m in chat.messages) _bubble(context, m),
        if (chat.busy)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                key: const Key('assistant_busy'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(tr('جارٍ البحث…')),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _bubble(BuildContext context, AssistantChatMessage m) {
    final scheme = Theme.of(context).colorScheme;
    final user = m.fromUser;
    const maxWidth = kAssistantPanelWidth * 0.9;
    if (m.isError) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          key: const Key('assistant_kb_error'),
          constraints: const BoxConstraints(maxWidth: maxWidth),
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(PhosphorIconsBold.warningCircle,
                  size: IconScale.medium, color: scheme.onErrorContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(m.text,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onErrorContainer, height: 1.5)),
              ),
            ],
          ),
        ),
      );
    }
    return Align(
      alignment:
          user ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        key: Key(user ? 'assistant_user_bubble' : 'assistant_answer_bubble'),
        constraints: const BoxConstraints(maxWidth: maxWidth),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: user ? scheme.primaryContainer : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: user
            ? Text(m.text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onPrimaryContainer, height: 1.5))
            : AssistantAnswerView(
                answer: m.answer!,
                onOpenScreen: widget.onOpenScreen,
                canOpenScreen: widget.canOpenScreen,
                onOpenAction: widget.onOpenAction,
                actionBlockMessage: widget.actionBlockMessage,
                onPickAlternative: m.question == null ? null : (id) => _pick(m, id),
              ),
      ),
    );
  }

  /// سببُ عدم فتح الشاشة («ليست متاحة لك») بدل الصمت.
  Widget _navNotice(BuildContext context) {
    final msg = ref.watch(assistantNavNoticeProvider);
    if (msg == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('assistant_nav_notice'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: scheme.surfaceContainerHighest,
      child: Row(
        children: [
          Icon(PhosphorIconsBold.lockKey, size: IconScale.action, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(msg, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }

  Widget _composer(BuildContext context, bool busy) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const Key('assistant_input'),
              controller: _input,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              inputFormatters: [LengthLimitingTextInputFormatter(500)],
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: tr('اكتب سؤالك…'),
                border: const OutlineInputBorder(),
                isDense: false,
                constraints: const BoxConstraints(minHeight: kAssistantMinTarget),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: kAssistantMinTarget,
            height: kAssistantMinTarget,
            child: IconButton.filled(
              key: const Key('assistant_send_btn'),
              tooltip: tr('إرسال'),
              onPressed: busy ? null : _send,
              // السهمُ يتّجه مع اتجاه الكتابة: يُقلَب في RTL.
              icon: Transform.flip(
                flipX: Directionality.of(context) == TextDirection.rtl,
                child: const Icon(PhosphorIconsBold.paperPlaneTilt, size: IconScale.medium),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
