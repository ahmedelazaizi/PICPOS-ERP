// سطرُ الإدخال السريع وجدولُ البنود — الجزءُ الأيمنُ من شاشة «فاتورة جديدة».
part of 'picpos_invoice_form.dart';

/// نِسَب الأعمدة مشتركة بين الرأس والصفوف.
const _kIdxW = 4;

/// عمودُ الصنف — **وهو الذي يدفع ثمنَ عمود الخصم وحدَه**.
///
/// 🔴 عمودٌ ثامنٌ يُضاف بلا إعادةِ توزيعٍ يسرق من **كلّ** جارٍ بنسبته.
/// وقياسٌ عند ١٢٠٠ بكسل: حقلُ الكمّيّة ينزل من ٢٠ بكسلاً إلى ٩ — حقلٌ
/// لا يُكتَب فيه. فيُطرَح عرضُ الخصم من عرض الصنف، ويبقى مجموعُ
/// النِّسَب ٩٥ في النمطَين، **فتتطابق أعرضةُ الأعمدة السبعة الأخرى
/// بكسلاً بكسل**.
///
/// واسمُ الصنف يتحمّلها: سطران مع `ellipsis`، لا رقمٌ يُقرأ خطأً.
int _nameW(PicPosInvoiceKind kind) =>
    kind.supportsLineDiscount ? 33 - _kDiscW : 33;
const _kUnitW = 10;

/// وزنُ عمود الصنف — يرث وزنَ «الوحدة» حين تُدمج الوحدةُ داخلَ الخانة.
int _nameFlexOf(PicPosInvoiceKind kind, bool merged) =>
    _nameW(kind) + (merged ? _kUnitW : 0);
const _kQtyW = 13;
const _kPriceW = 12;

/// عمودُ «الخصم» — **يُضاف ولا يُزيح**.
///
/// نِسَبُ الأعمدة الأخرى تُركت كما هي حرفاً، فنمطُ المبيعات (الذي لا عمودَ
/// خصمٍ له) يبقى بتخطيطه السابق بلا إزاحةِ بكسل. راجع
/// [PicPosInvoiceKind.supportsLineDiscount].
const _kDiscW = 10;
const _kTaxW = 10;
const _kTotalW = 13;
const double _kDelW = 46;

/// مفتاحُ حقلِ البحث في سطر الإدخال السريع — يستهدفه الاختبارُ بالاسم لا
/// بالترتيب.
@visibleForTesting
const quickAddSearchKey = Key('picpos_quick_add_search');

/// شريطُ «أمر الشراء المصدر» — الاتّجاهُ الجديد بقرار المالك 2026-09-18.
///
/// ═══ ولماذا من هنا لا من هناك ═══
///
/// القائمُ اليومَ عكسُه: زرٌّ على شاشة الأوامر يُنشئ فاتورةً بلا أن يراها
/// أحد — بمخزن الأمر وتاريخِ اليوم وبلا رقم فاتورةِ مورّد. والاتّجاهُ
/// الجديد يجعل الفاتورةَ هي المستندَ الذي يُراجَع قبل أن يتحرّك المخزون.
///
/// ⚠️ **والأمرُ يُستهلَك بالحفظ لا بالربط**: الربطُ هنا اختيارٌ يُفَكّ،
/// والختمُ يقع في معاملة `createPurchaseInvoice` وحدَها.
class _PicPosOrderLinkBar extends StatelessWidget {
  const _PicPosOrderLinkBar({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    final linked = state.widget.purchaseOrders
        .where((o) => o.id == state._sourceOrderId)
        .firstOrNull;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(
          color: linked != null
              ? AppColors.info.withValues(alpha: .55)
              : theme.dividerColor,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsBold.link,
              size: IconScale.compact, color: linked != null ? AppColors.info : muted),
          const SizedBox(width: 8),
          Text(tr('أمر الشراء المصدر'),
              style: TextStyle(
                  fontSize: FontScale.micro, fontWeight: FontWeight.w800, color: muted)),
          const SizedBox(width: 12),
          if (linked == null)
            OutlinedButton.icon(
              onPressed: () => state._linkPurchaseOrder(context),
              icon: const Icon(PhosphorIconsBold.link, size: IconScale.compact),
              label:  Text(tr('ربط أمر شراء'),
                  style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w700)),
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            )
          else ...[
            Flexible(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  linked.orderNumber,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w800,
                    color: AppColors.info,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: tr('فكّ الربط — البنودُ تبقى'),
              onPressed: state._unlinkPurchaseOrder,
              icon: const Icon(PhosphorIconsBold.x, size: 13),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            ),
          ],
          const Spacer(),
          if (linked != null)
            Flexible(
              child: Text(
                tr('يُستهلَك الأمرُ بحفظ الفاتورة'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                    fontSize: FontScale.micro, fontWeight: FontWeight.w600, color: muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// سطرُ الإدخال السريع — باركودٌ عريضٌ ثمّ كمّيّةٌ ثمّ إضافة.
class _PicPosQuickAdd extends StatelessWidget {
  const _PicPosQuickAdd({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    final field = _fField(context);
    // الارتفاعاتُ تتبع مقياسَ الخطّ (١٫٣) فلا يُقصّ نصُّ التسمية.
    // ≥ ٣٦ مكتبيّاً و٤٤ للمس (المرحلة ٢) — مع مقياس الخطّ.
    final fh = state._density
        .fieldHeightAt(MediaQuery.textScalerOf(context).scale(1));

    return Container(
      height: fh + 20,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          // ── الباركود / البحث ────────────────────────────────────────
          Expanded(
            child: Container(
              height: fh,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: field,
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: .55),
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Row(
                children: [
                  const Icon(PhosphorIconsBold.barcode,
                      size: IconScale.action, color: AppColors.primary),
                  const SizedBox(width: 9),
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
                          fontSize: FontScale.compat125, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        hintText: tr('امسح الباركود أو اكتب اسم الصنف…'),
                        hintStyle: TextStyle(fontSize: FontScale.compat125, color: muted),
                      ),
                    ),
                  ),
                  // شارةُ F2 — والاختصارُ موصولٌ فعلاً أدناه، لا مرسومٌ فقط.
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.cardColor,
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
            ),
          ),
          const SizedBox(width: 9),

          // ── الكمّيّة ────────────────────────────────────────────────
          _box(
            context,
            width: 112,
            label: tr('الكمية'),
            child: TextField(
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              controller: TextEditingController(
                text: state._quickQty == state._quickQty.roundToDouble()
                    ? state._quickQty.toInt().toString()
                    : state._quickQty.toString(),
              ),
              style: const TextStyle(
                  fontSize: FontScale.compat125, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: (v) =>
                  state._quickQty = NumberUtils.tryParseLocale(v) ?? 1,
            ),
          ),
          const SizedBox(width: 9),

          // ── زرُّ الإضافة ────────────────────────────────────────────
          Material(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: () => _submit(context),
              child:  Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: 18, vertical: (fh - 18) / 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(PhosphorIconsBold.plus, size: 15, color: Colors.white),
                    const SizedBox(width: 7),
                    Text(tr('إضافة'),
                        style: const TextStyle(
                            fontSize: FontScale.bodySmall,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),

          // ── بحثٌ متقدّم ─────────────────────────────────────────────
          OutlinedButton.icon(
            onPressed: () => _openPicker(context),
            icon: const Icon(PhosphorIconsBold.magnifyingGlass, size: 15),
            label:  Text(tr('بحث متقدم')),
            style: OutlinedButton.styleFrom(
              minimumSize: Size(0, fh),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
          ),
          if (state._canCreateProduct) ...[
            const SizedBox(width: 9),
            _PicPosNewProductButton(state: state, height: fh),
          ],
        ],
      ),
    );
  }

  Widget _box(
    BuildContext context, {
    required double width,
    required String label,
    required Widget child,
  }) {
    final muted = _fMuted(context);
    final fh = state._density
        .fieldHeightAt(MediaQuery.textScalerOf(context).scale(1));
    return Container(
      width: width,
      height: fh,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        color: _fField(context),
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: FontScale.micro, fontWeight: FontWeight.w800, color: muted)),
          Expanded(child: child),
        ],
      ),
    );
  }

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

/// جدولُ البنود — رأسٌ ثابتٌ، صفوفٌ مُفهرَسة، وتذييلُ إحصاء.
class _PicPosLinesTable extends StatelessWidget {
  const _PicPosLinesTable({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = state._lines;
    final scale = MediaQuery.textScalerOf(context).scale(1);

    return Container(
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) {
          // الوحدةُ تُدمج في خانة الصنف حين يضيق عمودُ الصنف عن ~٢٣٥ بكسل.
          final merged = picPosUnitMerged(
            width: c.maxWidth,
            nameFlex: _nameW(state.widget.kind),
            hasDiscount: state.widget.kind.supportsLineDiscount,
            textScale: scale,
          );
          // وإن لم يتّسع الجدولُ بعدها تمرَّرُ **بطاقةُ الجدول** أفقيّاً وحدَها
          // (الترويسةُ والشريطُ السفليُّ لا يتحرّكان).
          final minW = picPosTableMinWidth(merged: merged, textScale: scale);
          final needsScroll = c.maxWidth < minW;
          final body = Column(
            children: [
              _header(context, merged: merged),
              Expanded(
                child: lines.isEmpty
                    ? _empty(context)
                    // مُفهرَسٌ لا `Column` في `SingleChildScrollView`: فاتورةُ
                    // جملةٍ قد تحمل مئاتِ البنود، وبناءُ كلِّها في كلِّ إطارٍ
                    // هو العطبُ نفسُه الذي عولج في قائمة الفواتير.
                    : ListView.builder(
                        key: const Key('picpos_lines_list'),
                        controller: state._linesScroll,
                        itemCount: lines.length,
                        itemBuilder: (context, i) => _LineRow(
                          state: state,
                          index: i,
                          line: lines[i],
                          merged: merged,
                        ),
                      ),
              ),
            ],
          );
          return Column(
            children: [
              Expanded(
                child: needsScroll
                    ? SingleChildScrollView(
                        key: const Key('picpos_lines_hscroll'),
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(width: minW, child: body),
                      )
                    : body,
              ),
              _footer(context),
            ],
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, {required bool merged}) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    Widget cell(String t, int flex, {TextAlign? align}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              t,
              textAlign: align,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: state._density.fieldLabel,
                fontWeight: FontWeight.w800,
                color: muted,
              ),
            ),
          ),
        );

    return Container(
      height: 38 * PicPosInvoiceDensity.heightScale(
          MediaQuery.textScalerOf(context).scale(1)),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: _fField(context),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          cell('#', _kIdxW),
          cell(tr('الصنف'), _nameFlexOf(state.widget.kind, merged)),
          if (!merged) cell(tr('الوحدة'), _kUnitW),
          cell(tr('الكمية'), _kQtyW),
          cell(state.widget.kind.priceLabel, _kPriceW),
          if (state.widget.kind.supportsLineDiscount) cell(tr('الخصم'), _kDiscW),
          cell(tr('الضريبة'), _kTaxW),
          cell(tr('الإجمالي'), _kTotalW, align: TextAlign.end),
          const SizedBox(width: _kDelW),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context) {
    final muted = _fMuted(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(PhosphorIconsBold.plusCircle, size: 15, color: muted),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                tr('استخدم سطر الإدخال أعلاه أو اضغط F2 لإضافة صنف جديد للفاتورة'),
                style: TextStyle(
                  fontSize: FontScale.compat115,
                  fontWeight: FontWeight.w600,
                  color: muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    final t = state._totals;
    String n(double v) => v == v.roundToDouble()
        ? v.toInt().toString()
        : v.toStringAsFixed(AppConstants.decimalPlaces);

    Widget sep() => Container(
          width: 1,
          height: 16,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: theme.dividerColor,
        );

    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: _fField(context),
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      // ⚠️ **مجموعةُ الإحصاء في `Flexible` بقصد.** كانت ثلاثةَ نصوصٍ عاريةً
      // مع `Spacer` في صفٍّ واحد، فتفيض بـ١١٣ بكسل على شاشةِ ٨٠٠ — وهو
      // مقاسُ كثيرٍ من شاشات نقاط البيع لا حالةٌ نادرة. والفيضُ في Flutter
      // ليس قصّاً صامتاً بل شريطٌ أصفرُ وأسودُ فوق الواجهة.
      child: Row(
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(tr('{p0} بند', {'p0': t.lineCount}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: FontScale.compat115, fontWeight: FontWeight.w700)),
                ),
                sep(),
                Flexible(
                  child: Text(tr('إجمالي الكمية {p0}', {'p0': n(t.quantityTotal)}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: FontScale.compat115, fontWeight: FontWeight.w700)),
                ),
                sep(),
                Flexible(
                  child: Text(
                    // متوسّطٌ على صفرِ بنودٍ يعطي `NaN` لا استثناءً — فيُحرَس.
                    tr('متوسط قيمة البند {p0}', {'p0': n(t.lineCount == 0 ? 0 : t.subtotal / t.lineCount)}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.compat115,
                        fontWeight: FontWeight.w600,
                        color: muted),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(tr('المجموع الفرعي'),
              maxLines: 1,
              style: TextStyle(
                  fontSize: FontScale.compat115, fontWeight: FontWeight.w600, color: muted)),
          const SizedBox(width: 9),
          Text(
            t.subtotal.toStringAsFixed(AppConstants.decimalPlaces),
            maxLines: 1,
            style: const TextStyle(
              fontSize: FontScale.bodyLarge,
              fontWeight: FontWeight.w800,
              fontFeatures: [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// صفُّ بندٍ واحد — كمّيّةٌ بمُنقِصٍ ومُزيد، وسعرٌ محرَّر، وحبّةُ ضريبةٍ تُنقَر.
class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.state,
    required this.index,
    required this.line,
    this.merged = false,
  });

  final _PicPosInvoiceFormState state;
  final int index;
  final PicPosInvoiceLine line;

  /// الوحدةُ مدمجةٌ في خانة الصنف (العرضُ الضيّق).
  final bool merged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = _fMuted(context);
    final field = _fField(context);
    final d = state._density;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final fh = d.fieldHeightAt(scale);
    final isLast = state._lastAddedProductId == line.productId;

    return Container(
      key: ValueKey('picpos_line_row_${line.productId}'),
      constraints: BoxConstraints(minHeight: fh + 2 * d.rowPad),
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: d.rowPad),
      decoration: BoxDecoration(
        // آخرُ صنفٍ أُضيف: تظليلٌ وشريطٌ جانبيٌّ (قرار المالك أ).
        color: isLast ? AppColors.primary.withValues(alpha: .08) : null,
        border: Border(
          bottom: BorderSide(color: theme.dividerColor),
          left: isLast && Directionality.of(context) == ui.TextDirection.ltr
              ? const BorderSide(color: AppColors.primary, width: 4)
              : BorderSide.none,
          right: isLast && Directionality.of(context) == ui.TextDirection.rtl
              ? const BorderSide(color: AppColors.primary, width: 4)
              : BorderSide.none,
        ),
      ),
      child: Column(
        children: [
          Row(children: [
          // ── الترتيب ─────────────────────────────────────────────────
          Expanded(
            flex: _kIdxW,
            child: Center(
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: field,
                  border: Border.all(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: FontWeight.w800,
                    color: muted,
                  ),
                ),
              ),
            ),
          ),

          // ── الصنف ───────────────────────────────────────────────────
          Expanded(
            flex: _nameFlexOf(state.widget.kind, merged),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      line.productName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: d.fieldText, fontWeight: FontWeight.w700),
                    ),
                  ),
                  // الوحدةُ داخل خانة الصنف على العرض الضيّق (شارةٌ صغيرة).
                  if (merged && line.unitName.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      key: Key('picpos_line_unit_chip_${line.productId}'),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: AppColors.info.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        line.unitName,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: FontScale.micro,
                          fontWeight: FontWeight.w800,
                          color: AppColors.info,
                        ),
                      ),
                    ),
                  ],
                  // شارةُ «آخر إضافة» (تختفي على الضيّق: التظليلُ يكفي).
                  if (isLast && !merged) ...[
                    const SizedBox(width: 6),
                    Container(
                      key: const Key('picpos_last_added_tag'),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        tr('آخر إضافة'),
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: FontScale.micro,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // ── الوحدة ──────────────────────────────────────────────────
          if (!merged)
          Expanded(
            flex: _kUnitW,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Container(
                height: fh - 8,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  line.unitName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FontScale.compat115,
                    fontWeight: FontWeight.w800,
                    color: AppColors.info,
                  ),
                ),
              ),
            ),
          ),

          // ── الكمّيّة ────────────────────────────────────────────────
          Expanded(
            flex: _kQtyW,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Container(
                height: fh,
                // الحدُّ يُرسَم فوق المحتوى (لا حشواً) فيبقى هدفُ ± بكامل h (≥ ٣٦).
                decoration: BoxDecoration(
                  color: field,
                  borderRadius: BorderRadius.circular(9),
                ),
                foregroundDecoration: BoxDecoration(
                  border: Border.all(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _step(
                      height: fh,
                      icon: PhosphorIconsBold.minus,
                      color: muted,
                      // الكمّيّةُ لا تنزل تحت واحد: صفرٌ يعني سطراً بلا
                      // أثرٍ ماليّ، وسالبٌ يقلب اتّجاهَ حركة المخزون.
                      onTap: line.quantity <= 1
                          ? null
                          : () => state._updateLine(
                                index,
                                line.copyWith(quantity: line.quantity - 1),
                              ),
                    ),
                    Expanded(
                      child: _QtyField(
                        key: ValueKey('qty_${line.productId}'),
                        quantity: line.quantity,
                        // أ — الانتقالُ إلى كمّيّة آخرِ صنفٍ أُضيف.
                        focusTicket: isLast ? state._qtyFocusTicket : 0,
                        onCommit: (q) => state._updateLine(
                          index,
                          line.copyWith(quantity: q),
                        ),
                      ),
                    ),
                    _step(
                      height: fh,
                      icon: PhosphorIconsBold.plus,
                      color: AppColors.primary,
                      onTap: () => state._updateLine(
                        index,
                        line.copyWith(quantity: line.quantity + 1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── السعر ───────────────────────────────────────────────────
          Expanded(
            flex: _kPriceW,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Container(
                height: fh,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: field,
                  border: Border.all(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: AlignmentDirectional.centerStart,
                child: TextField(
                  readOnly: state.widget.kind == PicPosInvoiceKind.purchase &&
                    !state.widget.purchaseCostEditable,
                  key: ValueKey('price_${line.productId}'),
                  controller: TextEditingController(
                    text: line.unitPrice
                        .toStringAsFixed(AppConstants.decimalPlaces),
                  ),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.start,
                  style: const TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [ui.FontFeature.tabularFigures()],
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onSubmitted: (v) => state._updateLine(
                    index,
                    line.copyWith(
                        unitPrice: NumberUtils.tryParseLocale(v) ??
                            line.unitPrice),
                  ),
                  onTapOutside: (_) => FocusScope.of(context).unfocus(),
                ),
              ),
            ),
          ),

          // ── الخصم — مبلغٌ لكلّ صنف (المشتريات وحدَها) ──────────────
          //
          // 🔴 **البوّابةُ هي عينُها التي تكتب المفتاحَ في خريطة الحفظ**
          // (`PicPosInvoiceLine.toSaveMap`). فلا يُعرَض حقلٌ لنمطٍ لا يقرؤه
          // مسارُ حفظه: المستخدمُ يكتب خصماً ويراه في الإجمالي ثمّ يُحفَظ
          // بلا خصم.
          if (state.widget.kind.supportsLineDiscount)
            Expanded(
              flex: _kDiscW,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Container(
                  height: fh,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: field,
                    border: Border.all(
                      color: line.appliedDiscount > 0
                          ? AppColors.warning.withValues(alpha: .55)
                          : theme.dividerColor,
                    ),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  // بند ٧: مبلغٌ أو نسبة (زرُّ «قيمة/%» داخل الخانة). المعروضُ هو
                  // المحصورُ في `appliedDiscount` لا الخامُ — راجع الحقل.
                  child: PicPosLineDiscountField(
                    key: ValueKey('discount_cell_${line.productId}'),
                    line: line,
                    textColor:
                        line.appliedDiscount > 0 ? AppColors.warning : null,
                    onChanged: (amount) => state._updateLine(
                      index,
                      line.copyWith(discount: amount),
                    ),
                  ),
                ),
              ),
            ),

          // ── الضريبة — حبّةٌ تُنقَر للتبديل ──────────────────────────
          Expanded(
            flex: _kTaxW,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _TaxPill(
                enabled: line.taxEnabled,
                rate: line.taxRate,
                onTap: () => state._updateLine(
                  index,
                  line.copyWith(taxEnabled: !line.taxEnabled),
                ),
                onLongPress: () => state._pickLineTaxRate(index),
                onSecondaryTap: () => state._pickLineTaxRate(index),
              ),
            ),
          ),

          // ── الإجمالي ────────────────────────────────────────────────
          Expanded(
            flex: _kTotalW,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    line
                        .displayTotal(
                            pricesIncludeTax: state.widget.pricesIncludeTax)
                        .toStringAsFixed(AppConstants.decimalPlaces),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FontScale.bodySmall,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  if (line.displayTax(
                          pricesIncludeTax: state.widget.pricesIncludeTax) >
                      0)
                    Text(
                      tr('منها ضريبة {p0}', {'p0': line
                          .displayTax(
                              pricesIncludeTax: state.widget.pricesIncludeTax)
                          .toStringAsFixed(AppConstants.decimalPlaces)}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.micro,
                        fontWeight: FontWeight.w600,
                        color: muted,
                      ),
                    ),
                ],
              ),
            ),
          ),

          // ── الحذف ───────────────────────────────────────────────────
          SizedBox(
            width: _kDelW,
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => state._removeLine(index),
                  child: Container(
                    // ≥ ٣٦×٣٦ (٤٤ للمس): هدفُ الحذف بقدر ارتفاع الحقل.
                    width: fh,
                    height: fh,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.dividerColor),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(PhosphorIconsBold.trash,
                        size: 13, color: AppColors.error),
                  ),
                ),
              ),
            ),
          ),
          ]),
          if (state.widget.kind == PicPosInvoiceKind.purchase && line.trackExpiry)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 38, top: 8, end: 42),
              child: Row(children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('batch_${line.productId}'),
                    initialValue: line.batchNumber ?? '',
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: tr('رقم الدفعة'),
                    ),
                    onChanged: (value) => state._updateLine(
                      index, state._lines[index].copyWith(batchNumber: value)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: line.expiryDate ?? DateTime.now(),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        state._updateLine(index,
                            state._lines[index].copyWith(expiryDate: picked));
                      }
                    },
                    icon: const Icon(PhosphorIconsBold.calendarBlank, size: IconScale.small),
                    label: Text(line.expiryDate == null
                        ? tr('تاريخ الصلاحية')
                        : '${tr('تاريخ الصلاحية')}: ${line.expiryDate!.toIso8601String().substring(0, 10)}'),
                  ),
                ),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _step({
    required double height,
    required IconData icon,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 36,
        height: height,
        child: Icon(
          icon,
          size: 13,
          color: onTap == null ? color.withValues(alpha: .3) : color,
        ),
      ),
    );
  }
}
