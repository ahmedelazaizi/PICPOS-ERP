// ترويسةُ الفاتورة المضغوطة بصفّين — تتحوّل لثلاثة أعمدة عند ضيق الحاوية.
// نُقلت من picpos_invoice_form.dart (حدُّ حجم الملف) ثم أُعيد تخطيطُها.
part of 'picpos_invoice_form.dart';

/// شريطُ بيانات المستند — كتلةُ الطرف ثمّ حقولٌ متساوية.
class _PicPosDocBar extends StatelessWidget {
  const _PicPosDocBar({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    final w = state.widget;
    final party = state._party;

    final d = state._density;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final fields = <String, Widget>{
      'date': _field(
        context,
        icon: PhosphorIconsBold.calendarBlank,
        label: tr('التاريخ والوقت'),
        value: '${state._date.toString().substring(0, 10)} · '
            '${state._date.hour.toString().padLeft(2, '0')}:'
            '${state._date.minute.toString().padLeft(2, '0')}',
        trailing: PhosphorIconsBold.caretDown,
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: state._date,
            firstDate: DateTime(2020),
            lastDate: DateTime.now().add(const Duration(days: 365)),
          );
          if (picked != null) {
            state.setState(() => state._date = picked);
          }
        },
      ),
      'number': _field(
        context,
        icon: PhosphorIconsBold.hash,
        label: tr('رقم الفاتورة'),
        value: w.invoiceNumberPreview,
        // مقفولٌ كما في التصميم: الرقمُ يولّده الخادمُ تسلسليّاً، وحقلٌ
        // يقبل تحريراً ثمّ يُتجاهَل أسوأُ من حقلٍ مقفول.
        trailing: PhosphorIconsBold.lockSimple,
        valueColor: muted,
      ),
      if (!w.kind.isSales)
        'seller': _supplierInvoiceField(context)
      else if (w.userName.isNotEmpty)
        'seller': _field(
          context,
          icon: PhosphorIconsBold.user,
          label: tr('البائع'),
          value: w.userName,
          // بلا سهمٍ: عرضٌ لا اختيار (اقرأ `userName` في الودجت).
          trailing: null,
        ),
      // 🔴 **الفرعُ مقفولٌ على فرع المخزن** — قرارُ المالك على تصميم
      //    `12.02.29`.
      //
      //    وهو في المحرّك ليس اختياراً: `createSalesInvoice` و
      //    `createPurchaseInvoice` كلاهما يشتقّ `branchId` من
      //    `warehouses.branch_id` حين لا يمرّره المنادي — وهذه الشاشةُ لا
      //    تمرّره. فمنتقي فرعٍ كان يَعِد بما لا يقع: يختار المستخدمُ فرعاً
      //    ويُختَم المستندُ على فرع المخزن، ثمّ يبحث عنه في تقارير فرعٍ آخر.
      'branch': _field(
        context,
        icon: PhosphorIconsBold.buildings,
        label: tr('الفرع'),
        value: state._selectedWarehouse == null
            ? tr('يتبع المخزن')
            : (state._selectedWarehouse!.branchName ?? tr('غير مخصّص لفرع')),
        trailing: PhosphorIconsBold.lockSimple,
        // ⚠️ مخزنٌ بلا فرعٍ ليس عطباً في العرض: المستندُ يُختَم
        //    `branch_id = NULL` فيسقط من كلّ تقريرٍ مرشَّحٍ بفرع. وقولُ ذلك
        //    قبل الحفظ أرخصُ من اكتشافه آخرَ الشهر.
        valueColor: state._selectedWarehouse != null &&
                state._selectedWarehouse!.branchName == null
            ? AppColors.warning
            : muted,
      ),
      'warehouse': _field(
        context,
        icon: PhosphorIconsBold.warehouse,
        label: tr('المخزن'),
        value: w.warehouses
                .where((x) => x.id == state._warehouseId)
                .firstOrNull
                ?.name ??
            tr('اختر'),
        trailing: PhosphorIconsBold.caretDown,
        valueColor: state._warehouseId == null ? AppColors.error : null,
        onTap: () => _pick(
          context,
          title: tr('المخزن'),
          options: w.warehouses,
          selected: state._warehouseId,
          onPick: (id) => state.setState(() => state._warehouseId = id),
        ),
      ),
      // الضريبةُ: عرضٌ مقفولٌ من إعداد «الأسعار شاملة الضريبة» (لا اختيارَ هنا).
      // والمشترياتُ دائماً غيرُ شاملة — الضريبةُ تُضاف على صافي السطر.
      'tax': _field(
        context,
        key: const Key('picpos_invoice_tax_mode_field'),
        icon: PhosphorIconsBold.percent,
        label: tr('الضريبة'),
        value: w.kind.isSales && w.pricesIncludeTax
            ? tr('شامل الضريبة')
            : tr('غير شامل الضريبة'),
        trailing: PhosphorIconsBold.lockSimple,
        valueColor: muted,
      ),
      // مركزُ الكلفة: **مثبَّتٌ للمبيعات** حين يحمله نطاقُ المستخدم/الفرع
      // (`initialCostCenterId`) وحرٌّ للمشتريات — قرارُ المالك 5.
      'cost': _field(
        context,
        icon: PhosphorIconsBold.crosshair,
        label: tr('مركز التكلفة'),
        value: w.costCenters
                .where((x) => x.id == state._costCenterId)
                .firstOrNull
                ?.name ??
            tr('بلا'),
        trailing: _costCenterLocked
            ? PhosphorIconsBold.lockSimple
            : PhosphorIconsBold.caretDown,
        onTap: _costCenterLocked
            ? null
            : () => _pick(
          context,
          title: tr('مركز التكلفة'),
          options: w.costCenters,
          selected: state._costCenterId,
          onPick: (id) => state.setState(() => state._costCenterId = id),
        ),
      ),
      // C2 — «حساب المبيعات»: اختيارٌ حرٌّ من كلّ حسابات الإيراد التفصيليّة
      // النشطة، وافتراضُه الحسابُ المربوطُ لغرض المبيعات.
      if (w.kind.isSales && w.revenueAccounts.isNotEmpty)
        'revAccount': _field(
          context,
          key: const Key('picpos_revenue_account_field'),
          icon: PhosphorIconsBold.chartLineUp,
          label: tr('حساب المبيعات'),
          value: w.revenueAccounts
                  .where((x) => x.id == state._revenueAccountId)
                  .firstOrNull
                  ?.name ??
              tr('الحساب الافتراضي'),
          trailing: PhosphorIconsBold.caretDown,
          onTap: () => _pick(
            context,
            title: tr('حساب المبيعات'),
            options: w.revenueAccounts,
            selected: state._revenueAccountId,
            onPick: (id) => state.setState(() => state._revenueAccountId = id),
          ),
        ),
      // J1b — «حساب المشتريات»: اختيارٌ من حسابات المصروف/الأصل التفصيليّة
      // النشطة، وافتراضُه الحسابُ المربوطُ الذي يدين له قيدُ المشتريات اليوم.
      if (!w.kind.isSales && w.purchaseAccounts.isNotEmpty)
        'purAccount': _field(
          context,
          key: const Key('picpos_purchase_account_field'),
          icon: PhosphorIconsBold.shoppingBag,
          label: tr('حساب المشتريات'),
          value: w.purchaseAccounts
                  .where((x) => x.id == state._purchaseAccountId)
                  .firstOrNull
                  ?.name ??
              tr('الحساب الافتراضي'),
          trailing: PhosphorIconsBold.caretDown,
          onTap: () => _pick(
            context,
            title: tr('حساب المشتريات'),
            options: w.purchaseAccounts,
            selected: state._purchaseAccountId,
            onPick: (id) => state.setState(() => state._purchaseAccountId = id),
          ),
        ),
    };

    // ═══ ترويسةٌ بصفّين على العريض، وثلاثةُ أعمدةٍ حين تضيق الحاوية ═══
    //
    // نقطةُ التحوّل تُقاس بعرض **الحاوية** (LayoutBuilder) لا النافذة، فتتبدّل
    // فورَ طيّ القائمة الجانبية أو إخفائها أو إظهارها، وتتضاعف بمقياس الخط.
    // الصفّ الأوّل: الطرف + الفرع + المخزن + مركز الكلفة + رقم الفاتورة + التاريخ.
    // والثاني: البائع (أو رقمُ فاتورة المورّد) + حساب المبيعات/المشتريات.
    // طريقةُ الدفع وتاريخُ الاستحقاق انتقلا إلى الشريط السفليّ (المرحلة ٢)، فصار
    // الصفُّ الثاني: البائع/رقم فاتورة المورّد + الضريبة (من الإعداد، مقفول) +
    // مركز الكلفة + حساب المبيعات/المشتريات — توزيعُ التصميم، وكلُّ صفٍّ يملأ العرضَ.
    final partyCell = _partyBlock(context, party);
    final row1 = <Widget>[
      partyCell,
      for (final k in const ['number', 'date', 'branch', 'warehouse'])
        if (fields[k] != null) fields[k]!,
    ];
    final row2Keys = <String>[
      for (final k in const ['seller', 'tax', 'cost', 'revAccount', 'purAccount'])
        if (fields[k] != null) k,
    ];
    final row2 = <Widget>[for (final k in row2Keys) fields[k]!];
    const row2Flex = {
      'seller': 15,
      'tax': 13,
      'cost': 15,
      'revAccount': 24,
      'purAccount': 24,
    };
    final cellH = d.headerCellHeightAt(scale);
    final pad = d.cellPad;
    final gap = d.gap + 2;
    return Container(
      key: const Key('picpos_invoice_header_card'),
      padding: EdgeInsets.all(pad + 4),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          Widget cell(Widget child) => SizedBox(
                height: cellH,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: theme.dividerColor),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: child,
                ),
              );
          if (picPosHeaderIsThreeColumns(c.maxWidth, scale)) {
            final cellW = (c.maxWidth - gap * 2) / 3;
            return Wrap(
              key: const Key('picpos_invoice_header_three_columns'),
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final w in [...row1, ...row2])
                  SizedBox(width: cellW, child: cell(w)),
              ],
            );
          }
          // كلُّ صفٍّ يملأ العرضَ بلا فراغٍ في طرفه (لا `Spacer`).
          Widget row(List<Widget> cells, List<int> flex) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < cells.length; i++) ...[
                    if (i > 0) SizedBox(width: gap),
                    Expanded(flex: flex[i], child: cell(cells[i])),
                  ],
                ],
              );
          return Column(
            key: const Key('picpos_invoice_header_two_rows'),
            children: [
              row(row1, const [26, 14, 17, 16, 17].sublist(0, row1.length)),
              if (row2.isNotEmpty) ...[
                SizedBox(height: gap),
                row(row2, [for (final k in row2Keys) row2Flex[k]!]),
              ],
            ],
          );
        },
      ),
    );
  }

  /// مركزُ الكلفة مقفولٌ في المبيعات حين يحمله نطاقُ المستخدم/الفرع.
  bool get _costCenterLocked =>
      state.widget.kind.isSales && state.widget.initialCostCenterId != null;
  Widget _partyBlock(BuildContext context, PicPosPartyOption? party) {
    // S4.4 — العميلُ النقديّ: الخانةُ حقلٌ نصّيٌّ لاسمه (بلا حساب).
    if (state._showOneTimeCustomer) {
      return _PicPosCashCustomerField(state: state);
    }
    return PicPosPartySearchField(
      parties: [...state.widget.parties, ...state._createdParties],
      selected: party,
      label: state.widget.kind.partyLabel,
      hint: tr('اختر {p0}', {'p0': state.widget.kind.partyLabel}),
      muted: _fMuted(context),
      fieldColor: _fField(context),
      textColor: Theme.of(context).textTheme.bodyLarge?.color,
      pendingCredit: (state._totals.net - state._paidRaw)
          .clamp(0, double.infinity)
          .toDouble(),
      onSelected: state._selectParty,
      onBrowse: () => _pickParty(context),
    );
  }

  Widget _supplierInvoiceField(BuildContext context) {
    final muted = _fMuted(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // مرنٌ كنظيره في [_field]: عمودُ المستند يتقاسم عرضَه بين خمسةِ
          // حقول، فعنوانٌ عاري النصِّ يفيض عن حصّته.
          Row(
            children: [
              Icon(PhosphorIconsBold.fileText, size: 11, color: muted),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  tr('رقم فاتورة المورد'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: state._density.fieldLabel,
                    fontWeight: FontWeight.w800,
                    color: muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          TextField(
            key: const Key('picpos_supplier_invoice_field'),
            controller: state._supplierInvoiceController,
            onChanged: (_) => state.setState(() {}),
            style: TextStyle(fontSize: state._density.fieldText, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              hintText: tr('اختياري'),
              hintStyle: TextStyle(
                fontSize: state._density.fieldText,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String label,
    required String value,
    IconData? trailing,
    Color? valueColor,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    return Material(
      key: key,
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Icon(icon, size: 11, color: muted),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: state._density.fieldLabel,
                        fontWeight: FontWeight.w800,
                        color: muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: state._density.fieldText,
                        fontWeight: FontWeight.w700,
                        color: valueColor ?? theme.textTheme.bodyLarge?.color,
                      ),
                    ),
                  ),
                  if (trailing != null)
                    Icon(trailing, size: 11, color: muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickParty(BuildContext context) async {
    final w = state.widget;
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => _SearchPickerDialog(
        title: tr('اختر {p0}', {'p0': w.kind.partyLabel}),
        items: [
          for (final p in [...w.parties, ...state._createdParties])
            (id: p.id, title: p.name, subtitle: p.meta),
        ],
      ),
    );
    if (picked != null) state._selectParty(picked);
  }

  Future<void> _pick(
    BuildContext context, {
    required String title,
    required List<PicPosNamedOption> options,
    required int? selected,
    required ValueChanged<int?> onPick,
  }) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => _SearchPickerDialog(
        title: tr('اختر {title}', {'title': title}),
        items: [
          for (final o in options) (id: o.id, title: o.name, subtitle: ''),
        ],
      ),
    );
    if (picked != null) onPick(picked);
  }
}
