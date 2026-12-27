// عدّاداتُ «العملاء والموردين» — سطرٌ خافتٌ في شريط الأدوات (التصميم B)، وهذا
// الملفُّ يختار **ما يُعدّ**.
//
// ⚠️ **وكلُّ عدّادٍ هنا مشتقٌّ من عمودٍ حقيقيّ** — راجع [PicPosPartyKpis].
// لا «متوسّطَ شراءٍ» ولا «نموَّ عملاءَ» لأن لا مصدرَ لهما في `parties`.
part of 'parties_picpos_screen.dart';

/// العدّاداتُ الأربعة.
///
/// تُبنى من [PicPosPartyKpis] المحسوبةِ على القائمة **الكاملة** لا المرشَّحة —
/// راجع تعليقَ الصنف: عدّادٌ يتغيّر مع كلّ ضغطةِ بحثٍ لا يُعلِم بشيء.
class PartiesSummaryStrip extends StatelessWidget {
  const PartiesSummaryStrip({
    super.key,
    required this.kpis,
    this.canSeeFigures = true,
  });

  final PicPosPartyKpis kpis;
  final bool canSeeFigures;

  @override
  Widget build(BuildContext context) {
    Widget figure(String label, String value, [PicPosTone? tone]) {
      final color = tone == null
          ? context.picposMuted
          : context.picposInk(tone);
      final style = TextStyle(
        fontSize: FontScale.caption,
        fontWeight: FontWeight.w600,
        color: color,
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: style),
          const SizedBox(width: 4),
          Text(
            value,
            style: style.copyWith(
              fontWeight: FontWeight.w800,
              color: tone == null ? context.picposText : color,
            ),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        figure(tr('إجمالي الأطراف'), '${kpis.total}'),
        figure(tr('عملاء'), '${kpis.customers}'),
        figure(tr('موردين'), '${kpis.suppliers}'),
        // ⚠️ الرابعةُ **متجاوزو حدّ الائتمان** لا «إجمالي الأرصدة»: الأخيرُ
        // رقمٌ يجمع مديناً ودائناً في خانةٍ واحدةٍ فيقرأ خطأً، وهذا عدٌّ
        // صريحٌ قابلٌ للتصرّف.
        figure(
          tr('تجاوزوا حد الائتمان'),
          canSeeFigures ? '${kpis.overLimitCount}' : '—',
          canSeeFigures && kpis.overLimitCount > 0 ? PicPosTone.bad : null,
        ),
      ],
    );
  }
}
