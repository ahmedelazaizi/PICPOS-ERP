part of 'reports_picpos_screen.dart';

/// مدخلا تقاريرٍ محاسبيّان يُخفيان في «لايت» (لا ترشيحَ بالنطاق في الكتالوج):
/// القوائمُ الماليةُ الختامية، وتسويةُ ضريبة القيمة المضافة مع الأستاذ.
const Set<String> kLiteHiddenReportEntryIds = <String>{
  'an_financial',
  'tx_vat_recon',
};

/// يُسقط مداخلَ المحاسبة من [cats] حين الإصدارُ الفعليُّ «لايت». «الكاملة»
/// تعيد القائمةَ نفسَها بلا تغيير.
List<PicposReportCategory> hideLiteReportEntries(
    List<PicposReportCategory> cats) {
  if (editionAllows(EditionFeature.financialStatements)) return cats;
  return [
    for (final c in cats)
      PicposReportCategory(
        id: c.id,
        title: c.title,
        icon: c.icon,
        color: c.color,
        mainReports: [
          for (final e in c.mainReports)
            if (!kLiteHiddenReportEntryIds.contains(e.id)) e,
        ],
        shortcuts: [
          for (final s in c.shortcuts)
            if (!kLiteHiddenReportEntryIds.contains(s.parentReportId)) s,
        ],
      ),
  ];
}