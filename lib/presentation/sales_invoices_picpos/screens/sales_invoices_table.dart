// ignore_for_file: library_private_types_in_public_api
// نسخةُ PicPos من قائمة فواتير البيع. المنطقُ (الحقولُ المعروضة، حجبُ
// المبالغ، الاختيارُ، الإجراءاتُ وحرّاسُها، شارةُ المرتجع) يبقى مطابقاً
// لتوأمِ UralCash — وأيُّ إصلاحٍ منطقيٍّ يتصلّح في المصدر أوّلاً ثمّ patch
// (مصيدة النسخ §٥.٨).
//
// ⚠️ **والشكلُ وحدَه هو الذي تباعد** (التصميم B، النمط B1): قائمةٌ بأسطرٍ
// دفتريّة + لوحةُ الفاتورة المختارة، وأفعالُ الصفّ في أسفل اللوحة.
//
// والقائمةُ `ListView.builder` عمداً: قائمةٌ بلا فهرسةٍ سبق أن جمّدت الشاشة.
part of 'sales_invoices_picpos_screen.dart';

/// زرار طباعة فاتورة البيع — `sales_print`. [labeled] زرُّ اللوحة بنصّه؛
/// والحارسُ واحدٌ في الشكلين.
@visibleForTesting
Widget buildSalesPrintButtonGuarded({
  required VoidCallback onPrint,
  bool labeled = false,
}) {
  return PermissionGuard(
    permission: PermissionCodes.salesPrint,
    allowManagerOverride: true,
    actionName: tr('طباعة فاتورة بيع'),
    onGranted: onPrint,
    child: labeled
        ? OutlinedButton.icon(
            key: const Key('sales_panel_print'),
            onPressed: onPrint,
            icon: const Icon(PhosphorIconsBold.printer, size: IconScale.small),
            label: Text(tr('طباعة الفاتورة')),
          )
        : IconButton(
            icon: const Icon(PhosphorIconsBold.printer, size: IconScale.action),
            color: AppColors.primary,
            tooltip: tr('طباعة'),
            onPressed: onPrint,
          ),
  );
}

/// أعرضُ الأعمدة الثابتة — مشتركةٌ بين سطر العناوين والأسطر كي لا ينحرفا.
const double _kColCheckW = 34;
const double _kColStatusW = 86;

/// دون هذا العرض يُطوى «التحصيل»: المتبقي تحت الإجمالي، والشريطُ في اللوحة.
const double _kSalesCompactList = 600;

/// حالةُ السداد المعروضة: تسميتُها ولونُها.
(String, PicPosTone) _salesStatusOf(
  InvoiceEntity invoice,
  double returnedAmount,
  double? remaining,
) {
  // حالةُ المرتجَعة تُقرأ من المتبقي المعروض لا «غير مدفوع».
  final shown = salesInvoiceSettlementStatus(
      status: invoice.status,
      total: invoice.total,
      paid: invoice.paid,
      returned: returnedAmount,
      openRemaining: remaining);
  if (shown == InvoiceStatus.paid) return (tr('مدفوع'), PicPosTone.ok);
  if (shown == InvoiceStatus.partial) return (tr('جزئي'), PicPosTone.warn);
  if (invoice.status == InvoiceStatus.cancelled) {
    return (tr('ملغي'), PicPosTone.bad);
  }
  return (tr('غير مدفوع'), PicPosTone.bad);
}

String _salesPartyName(
  InvoiceEntity invoice,
  Map<int, String> customerNames,
) {
  if (invoice.partyId == null) return tr('عميل نقدي');
  final found = customerNames[invoice.partyId];
  if (found != null) return found;
  // Spec 002 (B4): the lookup map should resolve every existing FK now
  // that we load inactive customers too. If we still hit the fallback,
  // the party row itself is missing locally — log it so operators can
  // see chronic gaps.
  debugPrint('[SalesList] customer name fallback for '
      'partyId=${invoice.partyId} on invoice ${invoice.invoiceNumber}');
  return tr('عميل #{p0}', {'p0': invoice.partyId});
}

String _salesDate(InvoiceEntity invoice) =>
    (invoice.createdAt ?? invoice.invoiceDate).toString().substring(0, 10);

/// أسماءُ المخزن والفرع ومركز التكلفة لفاتورة.
class _SalesPlaces {
  _SalesPlaces(WidgetRef ref) {
    final warehouses = ref.watch(allWarehousesProvider).value;
    if (warehouses != null) {
      for (final w in warehouses) {
        warehouseNames[w.id] = w.name;
        warehouseBranchId[w.id] = w.branchId;
      }
    }
    // Branch name lookup so the cashier can see which branch issued each
    // invoice — resolved via warehouse.branchId since SalesInvoices doesn't
    // carry a direct branchId column (yet — Level 3).
    final branches = ref.watch(allBranchesProvider).value;
    if (branches != null) {
      for (final b in branches) {
        branchNames[b.id] = b.name;
      }
    }
    // Cost center lookup — sales invoices store costCenterId directly
    final costCenters = ref.watch(allCostCentersProvider).value;
    if (costCenters != null) {
      for (final c in costCenters) {
        costCenterNames[c.id] = c.name;
      }
    }
  }

  final warehouseNames = <int, String>{};
  final warehouseBranchId = <int, int?>{};
  final branchNames = <int, String>{};
  final costCenterNames = <int, String>{};

  String warehouse(InvoiceEntity i) {
    final id = i.warehouseId;
    return id != null ? (warehouseNames[id] ?? 'WH#$id') : '—';
  }

  /// Prefer the direct branchId stamped on the invoice (L3). Falls back to
  /// resolving via warehouse → branch FK for legacy rows not yet backfilled.
  String branch(InvoiceEntity i) {
    final whId = i.warehouseId;
    final id =
        i.branchId ?? (whId != null ? warehouseBranchId[whId] : null);
    if (id == null) return '—';
    return branchNames[id] ?? tr('فرع #{brId}', {'brId': id});
  }

  // Spec 119 (Bug K) — «—» أنظفُ من «م.ت #6» حين يغيب مركزُ التكلفة من
  // الخريطة (سباقٌ مع delta pull، أو مركزٌ محذوف).
  String costCenter(InvoiceEntity i) => i.costCenterId != null
      ? (costCenterNames[i.costCenterId] ?? '—')
      : '—';
}

class SalesInvoicesTable extends ConsumerStatefulWidget {
  final Function(InvoiceEntity) onView;
  final Function(InvoiceEntity) onEdit;
  final Function(InvoiceEntity) onPrint;
  final Function(InvoiceEntity) onDelete;
  final Function(InvoiceEntity) onWhatsApp;

  const SalesInvoicesTable({
    super.key,
    required this.onView,
    required this.onEdit,
    required this.onPrint,
    required this.onDelete,
    required this.onWhatsApp,
  });

  @override
  ConsumerState<SalesInvoicesTable> createState() => _SalesInvoicesTableState();
}

class _SalesInvoicesTableState extends ConsumerState<SalesInvoicesTable> {
  /// الفاتورةُ المعروضةُ في اللوحة؛ بلا نقرٍ تُعرض أوّلُ القائمة.
  int? _focusedId;

  @override
  Widget build(BuildContext context) {
    final filteredInvoices = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.filteredInvoices));
    final customerNames = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.customerNames));
    final selectedInvoices = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.selectedInvoices));
    final returnedAmounts = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.returnedAmounts));
    final openRemaining = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.openRemaining));
    final places = _SalesPlaces(ref);
    final policyLocked = ref.watch(invoiceEditLockedProvider).value ?? true;
    final notifier = ref.read(salesInvoicesControllerProvider.notifier);

    final focused = filteredInvoices
            .where((i) => i.id == _focusedId)
            .firstOrNull ??
        filteredInvoices.firstOrNull;

    return Expanded(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
        child: PicPosSplitLayout(
          list: PicPosListBox(
            child: filteredInvoices.isEmpty
                ? _emptyState(context)
                : LayoutBuilder(
                    builder: (context, c) {
                      final compact = c.maxWidth < _kSalesCompactList;
                      return Column(
                        children: [
                          _HeaderRow(
                            compact: compact,
                            allSelected: selectedInvoices.length ==
                                filteredInvoices.length,
                            onToggleAll: notifier.toggleAllSelection,
                          ),
                          Expanded(
                            // مُفهرَسٌ — لا تُبنى إلا الأسطرُ المرئيّة.
                            child: ListView.builder(
                              itemCount: filteredInvoices.length,
                              itemBuilder: (context, i) {
                                final invoice = filteredInvoices[i];
                                return _InvoiceRow(
                                  invoice: invoice,
                                  compact: compact,
                                  focused: invoice.id == focused?.id,
                                  selected:
                                      selectedInvoices.contains(invoice.id),
                                  onToggleSelect: () =>
                                      notifier.toggleSelection(invoice.id!),
                                  onFocus: () => setState(
                                    () => _focusedId = invoice.id,
                                  ),
                                  returnedAmount:
                                      returnedAmounts[invoice.id] ?? 0.0,
                                  remaining: openRemaining[invoice.id],
                                  party:
                                      _salesPartyName(invoice, customerNames),
                                  places: places,
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          // لوحةُ التحديد الجماعيّ تبقى في الشجرة دائماً: رسالةُ نتيجة الحذف
          // تُعرض بعد أن يُفرَّغ التحديد.
          panel: SalesBatchActionBar(
            child: focused == null
                ? PicPosDetailPanel(
                    title: '',
                    empty: Center(
                      child: PicPosEmptyState(
                        icon: PhosphorIconsBold.receipt,
                        title: tr('الاستعلام عن فواتير المبيعات'),
                      ),
                    ),
                    children: const [],
                  )
                : SalesInvoicePanel(
                    key: ValueKey('sales_panel_${focused.id}'),
                    invoice: focused,
                    party: _salesPartyName(focused, customerNames),
                    places: places,
                    returnedAmount: returnedAmounts[focused.id] ?? 0.0,
                    remaining: openRemaining[focused.id],
                    policyLocked: policyLocked,
                    onView: widget.onView,
                    onEdit: widget.onEdit,
                    onPrint: widget.onPrint,
                    onDelete: widget.onDelete,
                    onWhatsApp: widget.onWhatsApp,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    // Issue 8 — distinguish "no invoices at all" from "filters narrowed
    // the result set to empty". The latter offers a reset so the user
    // doesn't have to clear each chip individually.
    final hasFilters =
        ref.read(salesInvoicesControllerProvider.notifier).hasActiveFilters;

    // ── فراغٌ لا يُفسَّر بالفلاتر (‏قرارُ المالك 2026-08-23) ──────────────
    // مستخدمٌ غيرُ مميّزٍ بلا إسنادِ فرعٍ يحصل على نطاقٍ فارغ، فيُحجَب عنه
    // **كلُّ** صفٍّ موسومٍ بفرع — حتى فاتورةٌ باعها بنفسه. والسياسةُ
    // «الفشلُ يُقفِل» مقصودةٌ أمنيّاً وتبقى، لكنّ نتيجتَها كانت شاشةً
    // فارغةً تقول «لا توجد فواتير» — وهي **كذبة**: الفواتيرُ موجودةٌ
    // ومحجوبة. فيُقال السببُ صراحةً بدل أن يُتَّهَم النظامُ بالضياع.
    final emptyScope = ref.watch(branchScopeProvider.select((s) => s.value))
            ?.isEmptyScope ??
        false;

    if (emptyScope && !hasFilters) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                PhosphorIconsBold.lockKey,
                size: IconScale.illustrationLarge,
                color: AppColors.warning.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 16),
              Text(
                tr('لا فروعَ مُسنَدةٌ لحسابك'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: context.picposMuted,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr('الفواتيرُ المرتبطةُ بفرعٍ مخفيّةٌ عنك حتى يُسنِد لك مديرُ النظام فرعاً واحداً على الأقل. وهذا ليس عطباً في البيانات — الفواتيرُ موجودةٌ ومحجوبة.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: FontScale.caption, color: context.picposMuted),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            hasFilters
                ? PhosphorIconsBold.funnelSimple
                : PhosphorIconsBold.receipt,
            size: IconScale.illustrationLarge,
            color: context.picposMuted.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 16),
          Text(
            hasFilters
                ? tr('لا نتائج تطابق الفلاتر الحالية')
                : tr('لا توجد فواتير مبيعات'),
            style: TextStyle(color: context.picposMuted),
          ),
          if (hasFilters) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(PhosphorIconsBold.arrowsCounterClockwise,
                  size: IconScale.small),
              label: Text(tr('إعادة تعيين الفلاتر')),
              onPressed: () => ref
                  .read(salesInvoicesControllerProvider.notifier)
                  .clearAllFilters(),
            ),
          ],
        ],
      ),
    );
  }
}

/// سطرُ عناوين الأعمدة — خارجَ التمرير كي يبقى ثابتاً.
class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.compact,
    required this.allSelected,
    required this.onToggleAll,
  });

  final bool compact;
  final bool allSelected;
  final VoidCallback onToggleAll;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: FontScale.micro,
      height: 15 / 11,
      fontWeight: FontWeight.w800,
      color: _mutedOf(context),
    );
    Widget label(String t, {TextAlign? align}) => Text(
          t,
          textAlign: align,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
    Widget two(String top, String bottom) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [label(top), label(bottom)],
        );

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: _kColCheckW,
            child: Checkbox(
              value: allSelected,
              onChanged: (_) => onToggleAll(),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          Expanded(flex: 10, child: two(tr('رقم الفاتورة'), tr('التاريخ'))),
          const SizedBox(width: 8),
          Expanded(
            flex: 12,
            child: two(tr('العميل'), tr('الفرع · المخزن · مركز التكلفة')),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: label(tr('الإجمالي'), align: TextAlign.end),
          ),
          if (!compact) ...[
            const SizedBox(width: 10),
            Expanded(flex: 9, child: label(tr('التحصيل'))),
          ],
          const SizedBox(width: 8),
          SizedBox(width: _kColStatusW, child: label(tr('الحالة'))),
        ],
      ),
    );
  }
}

/// سطرُ فاتورة: نقرُه يعرضها في اللوحة، ومربّعُه للتحديد الجماعيّ.
class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({
    required this.invoice,
    required this.compact,
    required this.focused,
    required this.selected,
    required this.onToggleSelect,
    required this.onFocus,
    required this.returnedAmount,
    required this.remaining,
    required this.party,
    required this.places,
  });

  final InvoiceEntity invoice;
  final bool compact;
  final bool focused;
  final bool selected;
  final VoidCallback onToggleSelect;
  final VoidCallback onFocus;
  final double returnedAmount;

  /// المتبقي المفتوح؛ `null` ⇒ لم يُقرأ.
  final double? remaining;
  final String party;
  final _SalesPlaces places;

  @override
  Widget build(BuildContext context) {
    final muted = _mutedOf(context);
    final (statusLabel, tone) =
        _salesStatusOf(invoice, returnedAmount, remaining);
    final strong = TextStyle(
      fontSize: FontScale.bodySmall,
      fontWeight: FontWeight.w800,
      color: context.picposText,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    final faint = TextStyle(
      fontSize: FontScale.micro,
      fontWeight: FontWeight.w600,
      color: muted,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    Widget line(String t, TextStyle style) => Text(
          t,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );

    return Material(
      color: focused
          ? context.picposSel2
          : Colors.transparent,
      child: InkWell(
        onTap: onFocus,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.picposHairline)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: _kColCheckW,
                child: Checkbox(
                  value: selected,
                  onChanged: (_) => onToggleSelect(),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              // ── الرقم + شارةُ المرتجع · التاريخ ───────────────────────
              Expanded(
                flex: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(child: line(invoice.invoiceNumber, strong)),
                        if (invoice.isLocked) ...[
                          const SizedBox(width: 4),
                          Tooltip(
                            message: tr('مُرحّلة محاسبياً'),
                            child: Icon(PhosphorIconsBold.lockSimple,
                                size: 11, color: muted),
                          ),
                        ],
                      ],
                    ),
                    line(_salesDate(invoice), faint),
                    // شارةُ المرتجع تُنبّه الكاشيرَ لمراجعة شاشة المرتجعات.
                    if (invoice.status == InvoiceStatus.returned ||
                        invoice.status == InvoiceStatus.partialReturn)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: _ReturnBadge(
                          full: invoice.status == InvoiceStatus.returned,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // ── العميل · الفرع · المخزن · مركز التكلفة ────────────────
              Expanded(
                flex: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    line(party, strong.copyWith(fontWeight: FontWeight.w700)),
                    line(
                      '${places.branch(invoice)} · '
                      '${places.warehouse(invoice)}'
                      '${editionAllows(EditionFeature.costCenters) ? ' · ${places.costCenter(invoice)}' : ''}',
                      faint,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // ── الإجمالي (محجوبٌ بـ`sales_amounts_view`) ──────────────
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AllPermissionsMaskedText(
                        allOf: kSalesFiguresCodes,
                        text: invoice.total
                            .toStringAsFixed(AppConstants.decimalPlaces),
                        style: strong.copyWith(fontSize: FontScale.body),
                      ),
                    ),
                    if (compact && (remaining ?? 0) > 0)
                      PermissionGuard.allOf(
                        allOf: kSalesFiguresCodes,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            tr('متبقي {p0}', {
                              'p0': remaining!.toStringAsFixed(
                                  AppConstants.decimalPlaces),
                            }),
                            style: faint,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // ── التحصيل: المدفوع · المتبقي · شريطٌ رفيع ───────────────
              //
              // الثلاثةُ محجوبةٌ بنفس الكود: المتبقي مشتقٌّ من الإجمالي
              // والمدفوع، فكشفُه وحدَه كان يسرّبهما.
              if (!compact) ...[
                const SizedBox(width: 10),
                Expanded(
                  flex: 9,
                  child: _CollectionCell(
                    paid: invoice.paid,
                    remaining: remaining,
                    total: invoice.total,
                    returned: returnedAmount,
                  ),
                ),
              ],
              const SizedBox(width: 8),
              SizedBox(
                width: _kColStatusW,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: PicPosPill(statusLabel, tone: tone),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
