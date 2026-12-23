part of 'journal_entries_picpos_screen.dart';

/// خانةُ رقمٍ في صفّ القيد — عرضٌ ثابتٌ كي تصطفَّ الأعمدةُ رأسيّاً.
///
/// ⚠️ **ولا تنكمش**: عرضٌ مرنٌ يجعل الأرقامَ تتزحزح مع طول البيان فتُقرأ
/// الأعمدةُ الثلاثةُ ملتويةً — وهي أرقامٌ تُقارَن بالعين.
class _NumCell extends StatelessWidget {
  const _NumCell({required this.value, required this.tint, this.bold = false});

  final double value;
  final Color tint;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 78,
      child: Text(
        journalMoney.format(value),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.end,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: tint,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
      ),
    );
  }
}
