part of 'picpos_payment_panel.dart';

/// زرُّ عمليّةٍ في العمود الأيسر: أيقونةٌ وتسميةٌ وشارةُ الاختصار.
///
/// المعطَّلُ يُميَّز بالأرضيّة والحبر الهادئ لا بالشفافيّة: شفافيّةُ 0.4 كانت
/// تُنزل التسميةَ تحت حدّ القراءة.
class _QsButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final double height;
  final double font;

  /// وصفُ الفعل في التلميح؛ يُلحَق به [shortcut] إن وُجد.
  final String hint;
  final String? shortcut;

  /// مُبرَزٌ بالأزرق (مختارٌ أو أساسيّ).
  final bool active;

  const _QsButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    required this.height,
    required this.font,
    required this.hint,
    this.shortcut,
    this.active = false,
  });

  /// أقلُّ عرضٍ تتّسع فيه شارةُ الاختصار بجوار التسمية؛ دونه يبقى التلميح.
  static const double _keyMinWidth = 118;

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    final enabled = onTap != null;
    final bg = !enabled
        ? t.canvas
        : active
        ? Color.alphaBlend(t.blue.withValues(alpha: 0.10), t.card)
        : t.card;
    final ink = !enabled
        ? PicPosText.labelOf(context)
        : active
        ? PicPosText.readableOn(context, t.blue, on: bg)
        : t.ink;
    return Tooltip(
      message: shortcut == null ? hint : '$hint · $shortcut',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: active && enabled ? ink : t.hairline),
          ),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Icon(icon, size: IconScale.compact, color: ink),
                const SizedBox(width: 5),
                Expanded(
                  child: _FitLabel(
                    label,
                    style: PicPosText.v(context, font, color: ink),
                  ),
                ),
                if (shortcut != null && box.maxWidth >= _keyMinWidth) ...[
                  const SizedBox(width: 4),
                  QsKeyChip(shortcut!, ink: PicPosText.labelOf(context)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// تسميةٌ في سطرٍ واحدٍ تصغر لتتّسع بدل أن تُقصّ بـ«…».
class _FitLabel extends StatelessWidget {
  final String text;
  final TextStyle style;

  const _FitLabel(this.text, {required this.style});

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Text(text, maxLines: 1, softWrap: false, style: style),
  );
}

/// شارةُ مفتاح الاختصار (`F4`).
class QsKeyChip extends StatelessWidget {
  final String label;
  final Color ink;

  const QsKeyChip(this.label, {super.key, required this.ink});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: ink.withValues(alpha: 0.45)),
    ),
    child: Text(
      label,
      textDirection: TextDirection.ltr,
      style: PicPosText.v(context, FontScale.micro, color: ink),
    ),
  );
}

/// طريقةُ دفعٍ مختصرة: أيقونةٌ فوق تسمية.
class _PayMethodButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final String hint;
  final VoidCallback? onTap;
  final double height;
  final double font;

  const _PayMethodButton({
    super.key,
    required this.label,
    required this.icon,
    required this.hint,
    required this.onTap,
    required this.height,
    required this.font,
  });

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    final ink = onTap == null ? PicPosText.labelOf(context) : t.ink;
    return Tooltip(
      message: hint,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: onTap == null ? t.canvas : t.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: t.hairline),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: IconScale.small, color: ink),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: PicPosText.v(context, font, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// عنوانُ قسمٍ في العمود الأيسر.
class _SectionTitle extends StatelessWidget {
  final String text;
  final double scale;

  const _SectionTitle(this.text, {required this.scale});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: 4 * scale),
    child: _FitLabel(
      text,
      style: PicPosText.v(
        context,
        FontScale.body * scale,
        color: QsTokens.of(context).ink,
      ),
    ),
  );
}

/// صفوفٌ من زرّين متساويين؛ المفردُ الأخيرُ يملأ صفَّه.
class _PairGrid extends StatelessWidget {
  final List<Widget> children;
  final double gap;

  const _PairGrid({required this.children, required this.gap});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < children.length; i += 2)
        Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: Row(
            children: [
              Expanded(child: children[i]),
              if (i + 1 < children.length) ...[
                SizedBox(width: gap),
                Expanded(child: children[i + 1]),
              ],
            ],
          ),
        ),
    ],
  );
}
