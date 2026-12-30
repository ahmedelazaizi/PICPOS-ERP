// عمودُ بيانات المستند (التصميم B «.docside»): الطرفُ ← القابلُ للتحرير ←
// المشتقُّ بقفل. يتمرّر وحدَه فلا يدفع البنودَ ولا الشريط.
// نُقلت من picpos_invoice_form.dart (حدُّ حجم الملف).
part of 'picpos_invoice_form.dart';

/// بياناتُ المستند — كتلةُ الطرف ثمّ الحقولُ عموداً واحداً.
class _PicPosDocBar extends StatelessWidget {
  const _PicPosDocBar({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final w = state.widget;
    final party = state._party;

    final fields = <String, Widget>{
      'date': _field(
        context,
        label: tr('التاريخ والوقت'),
        value: '${state._date.toString().substring(0, 10)} · ${formatClock(state._date)}',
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
      // مقفولٌ كما في التصميم: الرقمُ يولّده الخادمُ تسلسليّاً، وحقلٌ
      // يقبل تحريراً ثمّ يُتجاهَل أسوأُ من حقلٍ مقفول.
      'number': _locked(
        context,
        label: tr('رقم الفاتورة'),
        value: w.invoiceNumberPreview,
        trailing: PhosphorIconsBold.lockSimple,
      ),
      if (!w.kind.isSales)
        'seller': _supplierInvoiceField(context)
      else if (w.userName.isNotEmpty)
        // عرضٌ لا اختيار (اقرأ `userName` في الودجت).
        'seller': _locked(context, label: tr('البائع'), value: w.userName),
      // 🔴 **الفرعُ مقفولٌ على فرع المخزن** — قرارُ المالك على تصميم
      //    `12.02.29`.
      //
      //    وهو في المحرّك ليس اختياراً: `createSalesInvoice` و
      //    `createPurchaseInvoice` كلاهما يشتقّ `branchId` من
      //    `warehouses.branch_id` حين لا يمرّره المنادي — وهذه الشاشةُ لا
      //    تمرّره. فمنتقي فرعٍ كان يَعِد بما لا يقع: يختار المستخدمُ فرعاً
      //    ويُختَم المستندُ على فرع المخزن، ثمّ يبحث عنه في تقارير فرعٍ آخر.
      'branch': _locked(
        context,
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
            ? context.picposInk(PicPosTone.warn)
            : null,
      ),
      'warehouse': _field(
        context,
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
          onPick: state._selectWarehouse,
        ),
      ),
      // الضريبةُ: عرضٌ مقفولٌ من إعداد «الأسعار شاملة الضريبة» (لا اختيارَ هنا).
      // والمشترياتُ دائماً غيرُ شاملة — الضريبةُ تُضاف على صافي السطر.
      'tax': _locked(
        context,
        key: const Key('picpos_invoice_tax_mode_field'),
        label: tr('الضريبة'),
        value: w.kind.isSales && w.pricesIncludeTax
            ? tr('شامل الضريبة')
            : tr('غير شامل الضريبة'),
        trailing: PhosphorIconsBold.lockSimple,
      ),
      // مركزُ الكلفة: **مثبَّتٌ للمبيعات** حين يحمله نطاقُ المستخدم/الفرع
      // (`initialCostCenterId`) وحرٌّ للمشتريات — قرارُ المالك 5.
      if (editionAllows(EditionFeature.costCenters)) 'cost': _field(
        context,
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
      if (w.kind.isSales && w.revenueAccounts.isNotEmpty && editionAllows(EditionFeature.ledgerAccounts))
        'revAccount': _field(
          context,
          key: const Key('picpos_revenue_account_field'),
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
      if (!w.kind.isSales && w.purchaseAccounts.isNotEmpty && editionAllows(EditionFeature.ledgerAccounts))
        'purAccount': _field(
          context,
          key: const Key('picpos_purchase_account_field'),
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

    // طريقةُ الدفع وتاريخُ الاستحقاق في الشريط السفليّ.
    List<Widget> pick(List<String> keys) => [
      for (final k in keys)
        if (fields[k] != null) fields[k]!,
    ];
    const rule = Divider(height: 9);
    return Material(
      key: const Key('picpos_invoice_header_card'),
      color: theme.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _partyBlock(context, party),
              ),
            ),
            if (state._showOneTimeCustomer)
              _PicPosOneTimeCustomerBar(state: state),
            // «موظف البيع» تحت العميل وأوّلَ الحقول القابلة للتحرير. «البائع»
            // أدناه هو مستخدمُ الجلسة، عرضٌ لا اختيار.
            if (w.kind.isSales && w.salesEmployees.isNotEmpty)
              _salesEmployeeField(context),
            if (!w.kind.isSales) ...pick(const ['seller', 'date']),
            rule,
            ...pick(
              w.kind.isSales
                  ? const ['warehouse', 'date', 'cost', 'revAccount']
                  : const ['warehouse', 'cost', 'purAccount'],
            ),
            rule,
            ...pick(['number', 'branch', 'tax', if (w.kind.isSales) 'seller']),
            if (state._canLinkPurchaseOrder) ...[
              rule,
              _PicPosOrderLinkBar(state: state),
            ],
          ],
        ),
      ),
    );
  }

  /// SELL-1 — الموظفُ المسؤول عن البيع: اختياريٌّ، و«بلا» يلغي الاختيار.
  Widget _salesEmployeeField(BuildContext context) {
    final options = state.widget.salesEmployees;
    final selected = state._salesEmployee;
    return _field(
      context,
      key: const Key('picpos_sales_employee_field'),
      label: tr('موظف البيع'),
      value: selected?.name ?? tr('اختياري'),
      valueColor: selected == null ? _fMuted(context) : null,
      trailing: PhosphorIconsBold.caretDown,
      onTap: () => _pick(
        context,
        title: tr('موظف البيع'),
        options: [
          if (selected != null)
            PicPosNamedOption(id: -1, name: tr('بلا')),
          ...options,
        ],
        selected: selected?.id,
        onPick: (id) => state.setState(
          () => state._salesEmployee =
              options.where((o) => o.id == id).firstOrNull,
        ),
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

  /// تسميةٌ فوق خانةٍ بحدٍّ (`.f` في التصميم).
  Widget _labelled(BuildContext context, String label, Widget control) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: state._density.fieldLabel,
                fontWeight: FontWeight.w700,
                color: _fMuted(context),
              ),
            ),
            const SizedBox(height: 2),
            control,
          ],
        ),
      );

  double _controlHeight(BuildContext context) =>
      state._density.fieldHeightAt(MediaQuery.textScalerOf(context).scale(1));

  Widget _supplierInvoiceField(BuildContext context) {
    final theme = Theme.of(context);
    final style = TextStyle(
      fontSize: state._density.fieldText,
      fontWeight: FontWeight.w700,
    );
    return _labelled(
      context,
      tr('رقم فاتورة المورد'),
      Container(
        height: _controlHeight(context),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: AlignmentDirectional.centerStart,
        decoration: BoxDecoration(
          color: theme.cardColor,
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(10),
        ),
        child: TextField(
          key: const Key('picpos_supplier_invoice_field'),
          controller: state._supplierInvoiceController,
          onChanged: (_) => state.setState(() {}),
          style: style,
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            hintText: tr('اختياري'),
            hintStyle: style.copyWith(color: _fMuted(context)),
          ),
        ),
      ),
    );
  }

  Widget _field(
    BuildContext context, {
    Key? key,
    required String label,
    required String value,
    IconData? trailing,
    Color? valueColor,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return KeyedSubtree(
      key: key,
      child: _labelled(
        context,
        label,
        Material(
          color: onTap == null ? _fField(context) : theme.cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: theme.dividerColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: _controlHeight(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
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
                      Icon(
                        trailing,
                        size: IconScale.micro,
                        color: _fMuted(context),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// سطرٌ مشتقٌّ مقفول «تسمية … قيمة» (`.kv`).
  Widget _locked(
    BuildContext context, {
    Key? key,
    required String label,
    required String value,
    IconData? trailing,
    Color? valueColor,
  }) {
    final muted = _fMuted(context);
    final style = TextStyle(
      fontSize: state._density.fieldLabel,
      fontWeight: FontWeight.w800,
    );
    return InkWell(
      key: key,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 25),
        child: Row(
          children: [
            Text(
              label,
              style: style.copyWith(color: muted, fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: style.copyWith(color: valueColor),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 5),
              Icon(trailing, size: IconScale.micro, color: muted),
            ],
          ],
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
