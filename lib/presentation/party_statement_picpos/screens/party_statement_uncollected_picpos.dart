part of 'party_statement_picpos_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// «الشيكات غير المحصَّلة» + الأرقامُ الثلاثة — أسفلَ كشف العميل (P4-أ)
// ═══════════════════════════════════════════════════════════════════════════
//
// ⚠️ **قراءةٌ فقط — لا تغيّر الرصيدَ ولا مجموعَ الكشف.** الشيكُ يُخفض الرصيدَ
// والسقفَ **عند الاستلام** (وهذا ما يفعله النظام وقرارُ الشركة و-5)، والقسمُ
// **بيانٌ** يعرض ما لم يُحصَّل بعدُ دون خصمه مجدّداً. والحسابُ كلُّه في
// `domain/models/party_balance_breakdown.dart` (دالّةٌ نقيّةٌ ومجموعةُ حالاتٍ
// واحدة)؛ هنا عرضٌ فقط.

/// تسميةُ حالة ورقةٍ واردةٍ غير محصَّلة.
String _chequeStatusLabel(String s) => switch (s) {
  'pending' => tr('معلق'),
  'in_portfolio' => tr('في الحافظة'),
  'deposited' => tr('مودع'),
  'deposited_for_collection' => tr('برسم التحصيل'),
  'endorsed' => tr('مظهَّر'),
  'partially_cashed' => tr('محصّل جزئياً'),
  _ => s,
};

Color _chequeStatusTint(String s) => switch (s) {
  'endorsed' => _tintViolet,
  'deposited' || 'deposited_for_collection' => AppColors.primaryLight,
  _ => _tintWarn,
};

/// حالةُ الطرف **على مستوى الشركة (كلّ الفروع)** — قرار المالك 2026-11-27: لا
/// تتأثّر باختيار الفرع ولا بالمدى. الرصيدُ `parties.balance` الحيّ (سالب =
/// دائن للطرف، اصطلاحٌ لا يُغيَّر) لا رصيدُ الكشف الختاميّ، والأوراقُ الواردةُ
/// غيرُ المحصَّلة من كلّ الفروع. قراءةٌ فقط.
Future<({PartyBalanceBreakdown breakdown, List<CommercialPaperData> uncollected})>
_loadCompanyLevel(IPartiesRepository repo, int pid, Party? loaded) async {
  final received = await repo.getPartyReceivedPapers(pid);
  final uncollected = received
      .where((p) => isUncollectedChequeStatus(p.status))
      .toList();
  final live = await repo.getPartyById(pid);
  return (
    breakdown: partyBalanceBreakdown(
      balance: (live ?? loaded)?.balance ?? 0,
      uncollectedAmounts: uncollected.map((p) => p.amount),
    ),
    uncollected: uncollected,
  );
}

/// اتّجاهُ رصيدٍ بإشارة `parties.balance` للعميل: موجبٌ مدين، سالبٌ دائن.
String _customerBalanceSide(double balance) => balance == 0
    ? tr('مسوّى')
    : (balance > 0 ? tr('مدين على العميل') : tr('دائن للعميل'));

/// مؤشّراتُ الأرقام الثلاثة: الرصيد · منها غير محصَّل · المتاح للاسترداد.
List<PicPosHubKpi> _balanceTrioKpis(PartyBalanceBreakdown b) => [
  PicPosHubKpi(
    icon: PhosphorIconsBold.scales,
    label: tr('الرصيد'),
    value: _money(b.balance.abs()),
    tint: b.balance == 0
        ? _tintIdle
        : (b.balance > 0 ? _tintBrand : _tintOk),
    vs: _customerBalanceSide(b.balance),
  ),
  PicPosHubKpi(
    icon: PhosphorIconsBold.note,
    label: tr('منها غير محصَّل'),
    value: _money(b.uncollected),
    tint: b.uncollected > 0 ? _tintWarn : _tintIdle,
    vs: tr('{p0} شيك', {'p0': b.uncollectedCount}),
  ),
  PicPosHubKpi(
    icon: PhosphorIconsBold.handCoins,
    label: tr('المتاح للاسترداد'),
    value: _money(b.availableForRefund),
    tint: b.availableForRefund > 0 ? _tintOk : _tintIdle,
    vs: b.credit == 0
        ? tr('لا رصيد دائن')
        : tr('الدائن − غير المحصَّل'),
  ),
];

/// إيضاحٌ تحت المؤشّرات الثلاثة: نطاقُها الشركةُ لا الفرعُ ولا المدى.
Widget _companyLevelNote() => Builder(
  builder: (context) => Text(
    tr('على مستوى الشركة (كل الفروع) — لا يتأثر باختيار الفرع أو الفترة'),
    style: TextStyle(
      fontSize: FontScale.caption,
      fontWeight: FontWeight.w600,
      color: context.picposMuted,
    ),
  ),
);

/// قسمُ «الشيكات غير المحصَّلة»: الرقم · البنك · الاستحقاق · القيمة · الحالة،
/// وتذييلٌ بالعدد والإجمالي. بلا أوراقٍ ⇒ يُعرض القسمُ بعبارة «لا شيكات غير
/// محصَّلة» (لا يُحذف: غيابُه كان يُقرأ «لم يُحمَّل»).
Widget _uncollectedChequesSection(
  List<CommercialPaperData> papers,
  DateFormat df,
) {
  final total = partyBalanceBreakdown(
    balance: 0,
    uncollectedAmounts: papers.map((p) => p.amount),
  ).uncollected;
  return PicPosDataTable(
    title: tr('الشيكات غير المحصَّلة'),
    subtitle: tr(
      'بيانٌ فقط · الشيك يُخفض الرصيد عند الاستلام فلا يُخصم هنا مرّةً ثانية',
    ),
    minWidth: 640,
    columns: [
      PicPosTableColumn(tr('الرقم'), flex: 1.4),
      PicPosTableColumn(tr('البنك'), flex: 1.4),
      PicPosTableColumn(tr('الاستحقاق'), flex: 1.2),
      PicPosTableColumn(tr('القيمة'), flex: 1.2, align: PicPosCellAlign.end),
      // «حالة الشيك» لا «الحالة»: عمودُ «الحالة» في جدول الكشف فوقه يُطفأ بتخصيص
      // الأعمدة، ونصٌّ مطابقٌ هنا كان يُبقيه ظاهراً في الصفحة بعد إطفائه.
      PicPosTableColumn(tr('حالة الشيك'), flex: 1.4),
    ],
    rows: [
      for (final p in papers)
        PicPosTableRow(
          cells: [
            PicPosTextCell(
              p.paperNumber,
              icon: PhosphorIconsBold.note,
              tint: _chequeStatusTint(p.status),
            ),
            PicPosTextCell((p.bankName ?? '').isEmpty ? '—' : p.bankName!),
            PicPosTextCell(df.format(p.dueDate)),
            PicPosTextCell(_money(p.amount)),
            PicPosPillCell(
              _chequeStatusLabel(p.status),
              _chequeStatusTint(p.status),
            ),
          ],
        ),
    ],
    totals: papers.isEmpty
        ? null
        : [_count(papers.length, tr('شيك')), '', '', _money(total), ''],
    emptyLabel: tr('لا شيكات غير محصَّلة'),
  );
}
