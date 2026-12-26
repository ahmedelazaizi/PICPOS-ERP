// سطرُ الإدخال السريع (B4 «.addrow») — نُقل من picpos_invoice_lines.dart
// (سقفُ حجم الملف). المنطقُ كما هو.
part of 'picpos_invoice_form.dart';

/// سطرُ الإدخال السريع — باركودٌ عريضٌ ثمّ كمّيّةٌ ثمّ إضافة.
class _PicPosQuickAdd extends StatelessWidget {
  const _PicPosQuickAdd({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // الارتفاعاتُ تتبع مقياسَ الخطّ (١٫٣) فلا يُقصّ نصُّ التسمية.
    // ≥ ٣٦ مكتبيّاً و٤٤ للمس (المرحلة ٢) — مع مقياس الخطّ.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final fh = state._density.fieldHeightAt(scale);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final actions = <Widget>[
            _quantity(context, fh),
            const SizedBox(width: 8),
            _add(context, fh),
            const SizedBox(width: 8),
            // ── بحثٌ متقدّم ───────────────────────────────────────────
            TextButton.icon(
              onPressed: () => _openPicker(context),
              icon: const Icon(
                PhosphorIconsBold.magnifyingGlass,
                size: IconScale.compact,
              ),
              label: Text(tr('بحث متقدم')),
              style: TextButton.styleFrom(
                minimumSize: Size(0, fh),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
            if (state._canCreateProduct) ...[
              const SizedBox(width: 8),
              _PicPosNewProductButton(state: state, height: fh),
            ],
          ];
          // ضيّقٌ: البحثُ سطرٌ كاملٌ والأفعالُ تحته بدل أن يختنق الحقل.
          if (c.maxWidth < 600 * (scale < 1 ? 1 : scale)) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _search(context, fh),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                  ),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: _search(context, fh)),
              const SizedBox(width: 8),
              ...actions,
            ],
          );
        },
      ),
    );
  }

  /// ── الباركود / البحث ──
  Widget _search(BuildContext context, double fh) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    return Container(
      height: fh,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(
          color: AppColors.primary.withValues(alpha: .55),
          width: 1.5,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(
            PhosphorIconsBold.barcode,
            size: IconScale.action,
            color: AppColors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            // حقلُ البحث الموحّد: اسمٌ أو باركودٌ مباشرةً (اقتراحاتٌ
            // حيّة)؛ ومفتاحُ الحقل صريحٌ لا ترتيبٌ في الشجرة.
            child: UnifiedProductSearchField<PicPosProductOption>(
              textFieldKey: quickAddSearchKey,
              items: state.widget.products,
              nameOf: (p) => p.name,
              barcodesOf: (p) => [p.barcode],
              priceOf: (p) => p.priceFor(state.widget.kind),
              controller: state._searchController,
              focusNode: state._searchFocus,
              onSelected: state._addProduct,
              onNoMatch: (_) => _openPicker(context),
              style: const TextStyle(
                fontSize: FontScale.compat125,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: tr('امسح الباركود أو اكتب اسم الصنف…'),
                hintStyle: TextStyle(
                  fontSize: FontScale.compat125,
                  color: muted,
                ),
              ),
            ),
          ),
          // شارةُ F2 — والاختصارُ موصولٌ فعلاً، لا مرسومٌ فقط.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: _fField(context),
              border: Border.all(color: theme.dividerColor),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'F2',
              style: TextStyle(
                fontSize: FontScale.micro,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// ── الكمّيّة ──
  Widget _quantity(BuildContext context, double fh) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        tr('الكمية'),
        style: TextStyle(
          fontSize: state._density.fieldLabel,
          fontWeight: FontWeight.w700,
          color: _fMuted(context),
        ),
      ),
      const SizedBox(width: 6),
      Container(
        width: 72,
        height: fh,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: AlignmentDirectional.centerStart,
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).dividerColor),
          borderRadius: BorderRadius.circular(10),
        ),
        child: TextField(
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          controller: TextEditingController(
            text: state._quickQty == state._quickQty.roundToDouble()
                ? state._quickQty.toInt().toString()
                : state._quickQty.toString(),
          ),
          style: const TextStyle(
            fontSize: FontScale.compat125,
            fontWeight: FontWeight.w700,
          ),
          decoration: const InputDecoration(
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          onChanged: (v) =>
              state._quickQty = NumberUtils.tryParseLocale(v) ?? 1,
        ),
      ),
    ],
  );

  /// ── زرُّ الإضافة ──
  Widget _add(BuildContext context, double fh) => Material(
    color: AppColors.primary,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _submit(context),
      child: Container(
        constraints: BoxConstraints(minHeight: fh),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              PhosphorIconsBold.plus,
              size: IconScale.compact,
              color: Colors.white,
            ),
            const SizedBox(width: 6),
            Text(
              tr('إضافة'),
              style: const TextStyle(
                fontSize: FontScale.bodySmall,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// إدخالٌ من الحقل: باركودٌ مطابقٌ تماماً يُضاف فوراً، وإلّا فُتح المنتقي
  /// على النصّ المكتوب.
  ///
  /// والمطابقةُ الحرفيّةُ للباركود أوّلاً بقصد: قارئُ الباركود يُنهي بـEnter،
  /// ففتحُ حوارٍ عند كلّ مسحةٍ كان سيُبطل الغرضَ من القارئ.
  void _submit(BuildContext context) {
    final q = state._searchController.text.trim();
    if (q.isEmpty) {
      _openPicker(context);
      return;
    }
    final byBarcode = state.widget.products
        .where((p) => p.barcode.isNotEmpty && p.barcode == q)
        .firstOrNull;
    if (byBarcode != null) {
      state._addProduct(byBarcode);
      return;
    }
    final exact = state.widget.products
        .where((p) => p.name.toLowerCase() == q.toLowerCase())
        .firstOrNull;
    if (exact != null) {
      state._addProduct(exact);
      return;
    }
    _openPicker(context);
  }

  Future<void> _openPicker(BuildContext context) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => _SearchPickerDialog(
        title: tr('اختر صنفاً'),
        items: [
          for (final p in state.widget.products)
            (
              id: p.id,
              title: p.name,
              subtitle: p.sub.isNotEmpty
                  ? p.sub
                  : p.priceFor(state.widget.kind)
                      .toStringAsFixed(AppConstants.decimalPlaces),
            ),
        ],
      ),
    );
    if (picked == null) return;
    final p = state.widget.products.where((x) => x.id == picked).firstOrNull;
    if (p != null) state._addProduct(p);
  }
}
