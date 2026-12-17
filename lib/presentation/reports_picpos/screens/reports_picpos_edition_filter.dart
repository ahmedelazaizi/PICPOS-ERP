part of 'reports_picpos_screen.dart';

/// مداخلُ تقاريرَ تتبع المحاسبةَ والفوترةَ الإلكترونية وتُخفى في «لايت» (لا
/// ترشيحَ بالنطاق في الكتالوج): القوائمُ الماليةُ الختامية، وتسويةُ ضريبة
/// القيمة المضافة والمخزون والذمم مع الأستاذ، وتقريرُ الفوترة الإلكترونية.
const Set<String> kLiteHiddenReportEntryIds = <String>{
  'an_financial',
  'tx_vat_recon',
  'inv_gl_reconciliation',
  'cust_reconciliation',
  'tx_einvoice',
};

/// «أداء الفروع» يتبع ميزةَ الفروع (`FeatureKey.enterpriseBranches`) لا الإصدارَ
/// وحدَه: يُخفى في «لايت» حين تكون الفروعُ مطفأةً في سياسة الميزات.
const String kBranchPerformanceReportId = 'br_performance';

Set<String> _liteHiddenIds() => <String>{
      ...kLiteHiddenReportEntryIds,
      if (!AppConfig.features.flag(FeatureKey.enterpriseBranches))
        kBranchPerformanceReportId,
    };

/// يُسقط مداخلَ المحاسبة من [cats] حين الإصدارُ الفعليُّ «لايت». «الكاملة»
/// تعيد القائمةَ نفسَها بلا تغيير.
List<PicposReportCategory> hideLiteReportEntries(
    List<PicposReportCategory> cats) {
  if (editionAllows(EditionFeature.financialStatements)) return cats;
  final hidden = _liteHiddenIds();
  return [
    for (final c in cats)
      PicposReportCategory(
        id: c.id,
        title: c.title,
        icon: c.icon,
        color: c.color,
        mainReports: [
          for (final e in c.mainReports)
            if (!hidden.contains(e.id)) e,
        ],
        shortcuts: [
          for (final s in c.shortcuts)
            if (!hidden.contains(s.parentReportId)) s,
        ],
      ),
  ];
}