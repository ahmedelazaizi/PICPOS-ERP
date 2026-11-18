import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// Page shell of the pushed (non-tab) warehouse screens, in the same look as
/// the hero bar of the tab pages: the header gradient behind a title with the
/// standard back button, then [body], then an optional [bottom] action bar.
/// Display only: it owns no state and no logic.
class WhPageScaffold extends StatelessWidget {
  const WhPageScaffold({super.key, required this.title, this.titleDirection, required this.body, this.actions = const [], this.bottom, this.floatingActionButton});
  final String title;

  /// Force LTR for a code-like title (an order number) inside Arabic.
  final TextDirection? titleDirection;
  final Widget body;
  final List<Widget> actions;
  final Widget? bottom;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // dark-ok: text and icons on the brand gradient are white in both themes.
        foregroundColor: Colors.white,
        backgroundColor: Colors.transparent,
        flexibleSpace: SizedBox.expand(child: DecoratedBox(decoration: BoxDecoration(gradient: context.picposHeaderGradient))),
        titleTextStyle: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white), // dark-ok: on the gradient
        title: Text(title, textDirection: titleDirection, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [for (final a in actions) Padding(padding: const EdgeInsetsDirectional.only(end: PicPosSpacing.sm), child: a)],
      ),
      floatingActionButton: floatingActionButton,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: body),
        ?bottom,
      ]),
    );
  }
}

/// The save / send style: solid #15803D ([PicPosTokens.successStrong]), at
/// least [height] tall, white label. Used by every send button and every
/// "add" button of a form dialog so the confirm action looks the same everywhere.
ButtonStyle whSaveStyle({double height = PicPosTargets.primary}) => FilledButton.styleFrom(
      backgroundColor: PicPosTokens.successStrong,
      foregroundColor: Colors.white, // dark-ok: label on the success colour
      minimumSize: Size(PicPosTargets.min, height),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PicPosRadii.card)),
    );

/// Bottom bar of a form: an optional [summary] (e.g. the estimated total) and
/// the primary action. It stays visible with the soft keyboard open (the
/// forms need to reach it); the key goes on the [FilledButton] itself.
class WhActionBar extends StatelessWidget {
  const WhActionBar({super.key, required this.label, required this.onPressed, required this.buttonKey, this.summary, this.icon});
  final String label;
  final VoidCallback? onPressed;
  final Key buttonKey;
  final Widget? summary;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final text = Text(label, style: Theme.of(context).textTheme.primaryAction);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(PicPosSpacing.md),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (summary != null) ...[summary!, const SizedBox(height: PicPosSpacing.sm)],
            FilledButton(
              key: buttonKey,
              style: whSaveStyle(),
              onPressed: onPressed,
              child: icon == null ? text : Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon), const SizedBox(width: PicPosSpacing.sm), Flexible(child: text)]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One tappable row card (a task, an order, an approval, an outbox entry):
/// at least 64 dp tall, grows with the text scale, never clips. The key goes
/// on the card so a test (or a screen reader) finds the whole row.
class WhRowCard extends StatelessWidget {
  const WhRowCard({super.key, required this.title, this.titleDirection, this.subtitle, this.trailing, this.onTap});
  final String title;
  final TextDirection? titleDirection;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  static const minHeight = 64.0;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PicPosRadii.tile),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
      child: Material(
        color: context.picposCard,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: minHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.md, vertical: PicPosSpacing.sm),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title, textDirection: titleDirection, style: tt.titleSmall),
                    if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, style: tt.bodyMedium?.copyWith(color: context.picposMuted)),
                  ]),
                ),
                if (trailing != null) ...[const SizedBox(width: PicPosSpacing.sm), trailing!],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
