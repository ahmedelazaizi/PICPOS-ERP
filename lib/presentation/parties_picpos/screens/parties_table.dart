// جدولُ الأطراف (التصميم B · النمط B2 · `07-parties-B.html`): كلُّ شيءٍ يُقارَن
// في صفٍّ واحد، والأفعالُ ظاهرةٌ فيه لا خلف البطاقة.
//
// «الحذف» وحدَه تحت «المزيد»؛ والطرفُ النظاميُّ لا يُعرَض له فعلٌ سيُرفَض.
part of 'parties_picpos_screen.dart';

/// إجراءاتُ الصفّ — تُمرَّر من الشاشة لأن كلَّ واحدٍ منها يفتح حواراً أو مساراً
/// يحتاج `ref`، وهذا الملفُّ عرضٌ خالص.
class PartyRowActions {
  const PartyRowActions({
    required this.onStatement,
    required this.onEdit,
    required this.onVoucher,
    required this.onDelete,
    required this.onWhatsApp,
    this.onAssignRoute,
  });

  /// المرحلة و — إسنادُ العميل إلى مسار. `null` = بلا صلاحيّة إدارة التوزيع.
  final void Function(PicPosPartyCard)? onAssignRoute;

  final void Function(PicPosPartyCard) onStatement;
  final void Function(PicPosPartyCard) onEdit;
  final void Function(PicPosPartyCard) onVoucher;
  final void Function(PicPosPartyCard) onDelete;

  /// إرسالُ كشفِ حسابٍ أو مطالبةٍ على واتساب — يُفتَح من الشاشة لأنه
  /// يحتاج `ref` لفحصِ الصلاحية وقراءةِ رمز الدولة.
  final void Function(PicPosPartyCard) onWhatsApp;
}

/// «صرفٌ» للمورّد الصِّرف، و«قبضٌ» لكلّ من عداه — و«عميل مورد» منهم.
/// الشرطُ نفسُه يختار الحوارَ والصلاحيةَ والمسمّى، فلا يفترقون.
bool _paysOut({required bool isSupplier, required bool isCustomer}) =>
    isSupplier && !isCustomer;

/// عرضُ أعمدة الجدول الثابتة؛ الاسمُ يأخذ الباقي.
///
/// الضيّقُ (‏١١٠٠×٧٠٠) يطوي النوعَ تحت الاسم والحدَّ تحت الرصيد بدل أن يقصّهما.
class _PartyColumns {
  const _PartyColumns({required this.compact, required this.showRoute});

  final bool compact;
  final bool showRoute;

  static const double compactBelow = 1100;
  static const double gap = 8;
  static const double pad = 12;

  double get type => 76;
  double get route => compact ? 160 : 190;
  double get balance => compact ? 140 : 112;
  double get limit => 146;
  double get actions => compact ? 300 : 344;

  Widget lay({
    required Widget name,
    required Widget typeCell,
    required Widget routeCell,
    required Widget balanceCell,
    required Widget limitCell,
    required Widget actionsCell,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: pad),
    child: Row(
      children: [
        Expanded(child: name),
        if (!compact) ...[
          const SizedBox(width: gap),
          SizedBox(width: type, child: typeCell),
        ],
        if (showRoute) ...[
          const SizedBox(width: gap),
          SizedBox(width: route, child: routeCell),
        ],
        const SizedBox(width: gap),
        SizedBox(width: balance, child: balanceCell),
        if (!compact) ...[
          const SizedBox(width: gap),
          SizedBox(width: limit, child: limitCell),
        ],
        const SizedBox(width: gap),
        SizedBox(width: actions, child: actionsCell),
      ],
    ),
  );
}

/// صفُّ طرفٍ واحد.
class PartyRow extends StatelessWidget {
  const PartyRow({
    super.key,
    required this.party,
    required this.actions,
    this.canSeeFigures = true,
    this.showRoute = false,
    this.compact = false,
  });

  final PicPosPartyCard party;
  final PartyRowActions actions;
  final bool canSeeFigures;

  /// عمودُ «المسار» — قائمةُ العملاء وحدَها.
  final bool showRoute;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final columns = _PartyColumns(compact: compact, showRoute: showRoute);
    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: columns.lay(
        name: _name(context),
        typeCell: Text(
          party.typeLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _cellStyle(context),
        ),
        routeCell: showRoute
            ? PartyRouteRow(party: party, onAssign: actions.onAssignRoute)
            : const SizedBox.shrink(),
        balanceCell: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [_balance(context), if (compact) ..._limit(context)],
        ),
        limitCell: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: _limit(context),
        ),
        actionsCell: _actions(context),
      ),
    );
  }

  TextStyle _cellStyle(BuildContext context) => TextStyle(
    fontSize: FontScale.caption,
    fontWeight: FontWeight.w700,
    color: context.picposText,
  );

  Widget _name(BuildContext context) {
    final tint = _partyTint(context, party);
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            party.initials,
            maxLines: 1,
            style: TextStyle(
              fontSize: FontScale.micro,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      party.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        fontWeight: FontWeight.w800,
                        color: context.picposText,
                      ),
                    ),
                  ),
                  if (party.isSystem) ...[
                    const SizedBox(width: 6),
                    const SystemPartyBadge(),
                  ],
                ],
              ),
              Text(
                compact
                    ? '${party.typeLabel} · ${party.subtitle}'
                    : party.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FontScale.micro,
                  fontWeight: FontWeight.w600,
                  color: context.picposMuted,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // اللونُ يتبع الإشارة: موجبٌ = مدينٌ على الطرف (أخضر عندنا)، سالبٌ = له.
  Widget _balance(BuildContext context) => Text(
    // الإشارةُ تُعزَل يساراً ليمين: بلا هذا تُرسَم «35.000-» في العربيّة.
    canSeeFigures ? picposSigned(party.balanceLabel) : '—',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: FontScale.bodySmall,
      fontWeight: FontWeight.w800,
      color: context.picposInk(
        party.balance >= 0 ? PicPosTone.ok : PicPosTone.bad,
      ),
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    ),
  );

  List<Widget> _limit(BuildContext context) => [
    Text(
      canSeeFigures ? party.creditLimitLabel : '—',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: FontScale.micro,
        fontWeight: FontWeight.w700,
        color: context.picposMuted,
      ),
    ),
    if (canSeeFigures && party.isOverLimit)
      PicPosPill(tr('تجاوز حد الائتمان'), tone: PicPosTone.bad),
  ];

  Widget _textAction({
    required String key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: FontScale.caption,
        fontWeight: FontWeight.w700,
      ),
    );
    return OutlinedButton(
      key: Key(key),
      style: PicPosButtonStyles.dense(),
      onPressed: onPressed,
      child: compact
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: IconScale.compact),
                const SizedBox(width: 4),
                Flexible(child: text),
              ],
            ),
    );
  }

  Widget _actions(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Flexible(
        child: _textAction(
          key: 'party-statement',
          icon: PhosphorIconsBold.fileText,
          label: tr('كشف حساب'),
          onPressed: () => actions.onStatement(party),
        ),
      ),
      const SizedBox(width: 4),
      Flexible(
        child: _textAction(
          key: 'party-voucher',
          icon: PhosphorIconsBold.money,
          label:
              _paysOut(
                isSupplier: party.isSupplier,
                isCustomer: party.isCustomer,
              )
              ? tr('سند صرف')
              : tr('سند قبض'),
          onPressed: () => actions.onVoucher(party),
        ),
      ),
      const SizedBox(width: 4),
      PicPosIconButton(
        key: const Key('party-whatsapp'),
        dense: true,
        icon: PhosphorIconsBold.whatsappLogo,
        tooltip: tr('إرسال واتساب'),
        onPressed: () => actions.onWhatsApp(party),
      ),
      const SizedBox(width: 4),
      PicPosIconButton(
        key: const Key('party-edit'),
        dense: true,
        icon: PhosphorIconsBold.pencilSimple,
        tooltip: tr('تعديل'),
        onPressed: () => actions.onEdit(party),
      ),
      const SizedBox(width: 4),
      SizedBox(
        width: 32,
        height: 32,
        // J3 — الطرفُ النظاميُّ لا يُحذف: لا يُعرَض فعلٌ سيُرفَض.
        child: party.isSystem
            ? null
            : PopupMenuButton<String>(
                key: const Key('party-more'),
                tooltip: tr('المزيد'),
                padding: EdgeInsets.zero,
                icon: Icon(
                  PhosphorIconsBold.dotsThreeVertical,
                  size: IconScale.compact,
                  color: context.picposMuted,
                ),
                onSelected: (_) => actions.onDelete(party),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          PhosphorIconsBold.trash,
                          size: IconScale.small,
                          color: context.picposInk(PicPosTone.bad),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          tr('حذف'),
                          style: const TextStyle(fontSize: FontScale.caption),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    ],
  );
}

/// الجدولُ: رأسُ أعمدةٍ ثابتٌ وصفوفٌ تتمرّر وحدَها.
class PartiesTable extends StatelessWidget {
  const PartiesTable({
    super.key,
    required this.parties,
    required this.actions,
    this.canSeeFigures = true,
    this.showRoute = false,
  });

  final List<PicPosPartyCard> parties;
  final PartyRowActions actions;
  final bool canSeeFigures;

  /// قائمةُ العملاء تعرض مسارَ كلِّ عميلٍ ومنطقتَه ومندوبَه.
  final bool showRoute;

  /// أدنى عرضٍ قبل أن يبدأ التمريرُ الأفقيّ.
  static const double _minWidth = 780;

  @override
  Widget build(BuildContext context) {
    if (parties.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.users,
        title: tr('لا يوجد أطراف'),
        hint: tr('جرّب تغيير الترشيح أو مسح خانة البحث.'),
      );
    }

    return PicPosBox(
      radius: 17,
      child: LayoutBuilder(
        builder: (context, c) {
          final compact = c.maxWidth < _PartyColumns.compactBelow;
          final body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, compact),
              Expanded(
                child: ListView.builder(
                  itemCount: parties.length,
                  itemBuilder: (context, i) => PartyRow(
                    key: ValueKey(parties[i].id),
                    party: parties[i],
                    actions: actions,
                    canSeeFigures: canSeeFigures,
                    showRoute: showRoute,
                    compact: compact,
                  ),
                ),
              ),
            ],
          );
          if (c.maxWidth >= _minWidth) return body;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: _minWidth, child: body),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, bool compact) {
    Widget label(String text, [AlignmentGeometry? alignment]) => Align(
      alignment: alignment ?? AlignmentDirectional.centerStart,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: FontScale.caption,
          fontWeight: FontWeight.w800,
          color: context.picposMuted,
        ),
      ),
    );

    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: _PartyColumns(compact: compact, showRoute: showRoute).lay(
        name: label(tr('الاسم')),
        typeCell: label(tr('نوع الطرف')),
        routeCell: label(tr('المسار')),
        balanceCell: label(tr('الرصيد'), AlignmentDirectional.centerEnd),
        limitCell: label(tr('الحد الائتماني'), AlignmentDirectional.centerEnd),
        actionsCell: label(tr('إجراءات'), AlignmentDirectional.center),
      ),
    );
  }
}

/// لونُ سِمَةِ الطرف.
///
/// ⚠️ **نفسُ `getPartyTypeColor` حرفيّاً** (‏`party_helpers.dart`) بنفس ترتيب
/// الأولويّة — لا لوحةً جديدة. الفوركان يلوّنان نفسَ الطرف، فانحرافُ اللون
/// بينهما عيبٌ يُبلَّغ عنه لا ذوقٌ مختلف.
Color _partyTint(BuildContext context, PicPosPartyCard p) {
  if (p.isDeliveryCompany) return Colors.teal;
  if (p.isCustomer && p.isSupplier) return Colors.purple;
  if (p.isCustomer) return AppColors.primary;
  if (p.isSupplier) return AppColors.warning;
  return context.picposMuted;
}
