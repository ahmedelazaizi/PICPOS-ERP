// شاشةُ إدخال عرض السعر الكامل (ص٨ من تصميم الشركة) — PicPos، **غيرُ مربوطةٍ**
// بالتنقّل ولا بمسار حفظ (الربطُ في S6C.3): تعمل على
// [QuotationFormRepository] المجرَّدة و[PicPosDocLookups] النقيّة.
//
// 🔴 قرارُ المالك: مربعُ «الأسعار تشمل ضريبة المبيعات» **يعرض إعدادَ النظام
// ويحفظه لقطةً ولا يُعدَّل لكل عرض** — فهو مقفلٌ (`onChanged: null`) وقيمتُه
// من `QuotationDraft.pricesIncludeTax` (لقطةٌ تُثبَّت عند الإنشاء).
//
// الأسطرُ والشريطُ السفليُّ والحارسُ والكثافةُ من لبنات
// `sales_orders_picpos` المشتركة (لا نسخةَ موازية).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n/tr.dart';
import '../../core/navigation/dirty_screens_registry.dart';
import '../../domain/models/quotation_draft.dart';
import '../../domain/models/sales_document_line.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../invoice_form_picpos/picpos_party_search_field.dart';
import '../picpos_shell/picpos_surface.dart';
import '../sales_orders_picpos/picpos_doc_bar.dart';
import '../sales_orders_picpos/picpos_doc_issue_text.dart';
import '../sales_orders_picpos/picpos_doc_lines_card.dart';
import '../sales_orders_picpos/picpos_doc_lookups.dart';
import '../sales_orders_picpos/picpos_doc_widgets.dart';
import 'quotation_form_repository.dart';

/// فهرسٌ رمزيٌّ لشاشة عرض السعر في [DirtyScreensRegistry].
const int kQuotationFormDirtyScreenIndex = -7011;

class QuotationFormPicpos extends StatefulWidget {
  const QuotationFormPicpos({
    super.key,
    required this.repository,
    required this.lookups,
    required this.initial,
    this.systemTaxRate = 0,
    this.touchMode = false,
    this.dirtyRegistry,
    this.clock,
    this.onCancel,
    this.onSalesOrderCreated,
    this.onInvoiceCreated,
  });

  final QuotationFormRepository repository;
  final PicPosDocLookups lookups;
  final QuotationDraft initial;

  /// نسبةُ ضريبة المبيعات الافتراضية — للتسمية فقط «(١٦٪)».
  final double systemTaxRate;
  final bool touchMode;
  final DirtyScreensRegistry? dirtyRegistry;

  /// «اليوم» — يُحقَن في الاختبار (الافتراضي `DateTime.now`).
  final DateTime Function()? clock;
  final VoidCallback? onCancel;
  final ValueChanged<int>? onSalesOrderCreated;
  final ValueChanged<int>? onInvoiceCreated;

  @override
  State<QuotationFormPicpos> createState() => _QuotationFormPicposState();
}

class _QuotationFormPicposState extends State<QuotationFormPicpos>
    with PicPosDocDirtyGuard<QuotationFormPicpos> {
  late QuotationDraft _d = widget.initial
      .withNewTaxSnapshot(widget.lookups.systemPricesIncludeTax);
  late final _notes = TextEditingController(text: widget.initial.notes);
  bool _touched = false;
  bool _busy = false;
  String? _message;

  PicPosInvoiceDensity get _density =>
      PicPosInvoiceDensity.of(touchMode: widget.touchMode);
  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  DirtyScreensRegistry? get dirtyRegistry => widget.dirtyRegistry;
  @override
  int get dirtyScreenIndex => kQuotationFormDirtyScreenIndex;
  @override
  bool get docHasUnsavedData => _touched;

  @override
  void initState() {
    super.initState();
    registerDirtyGuard();
  }

  @override
  void dispose() {
    unregisterDirtyGuard();
    _notes.dispose();
    super.dispose();
  }

  void _edit(QuotationDraft next) {
    setState(() {
      _d = next;
      _touched = true;
      _message = null;
    });
    markDocEdited();
  }

  bool _gate({required bool approve}) {
    final b = [
      for (final i in _d.validate())
        if (approve || i != SalesDocumentIssue.noLines) i,
    ];
    if (b.isEmpty) return true;
    setState(() => _message = picposDocIssueText(b.first));
    return false;
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applySaved(QuotationDraft saved, String message) {
    setState(() {
      _d = saved;
      _message = message;
    });
    markDocSaved();
  }

  Future<void> _saveDraft() async {
    if (!_gate(approve: false)) return;
    await _run(() async {
      final saved = await widget.repository.saveDraft(_d);
      if (mounted) _applySaved(saved, tr('تم حفظ المسودة.'));
    });
  }

  Future<void> _saveAndApprove() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      final saved = await widget.repository.saveAndApprove(_d);
      if (mounted) _applySaved(saved, tr('تم حفظ العرض واعتماده.'));
    });
  }

  /// يحفظ أولاً إن لزم (التحويلُ على مستندٍ محفوظ) ثم ينفّذ [then].
  Future<void> _convert(
    Future<int> Function(int id) then,
    QuotationDraft Function(QuotationDraft cur, int made) after,
    String message,
    ValueChanged<int>? notify,
  ) async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      var cur = _d;
      if (cur.id == null || docIsDirty) {
        cur = await widget.repository.saveDraft(cur);
      }
      final id = cur.id;
      if (id == null) return;
      final made = await then(id);
      if (!mounted) return;
      _applySaved(after(cur, made), message);
      notify?.call(made);
    });
  }

  Future<void> _toOrder() => _convert(
        widget.repository.convertToSalesOrder,
        (cur, made) => cur.copyWith(
          status: QuotationStatus.convertedToOrder,
          convertedToSalesOrderId: made,
        ),
        tr('تم تحويل العرض إلى طلب بيع.'),
        widget.onSalesOrderCreated,
      );

  Future<void> _toInvoice() => _convert(
        widget.repository.convertToInvoice,
        (cur, made) => cur.copyWith(
          status: QuotationStatus.converted,
          convertedToInvoiceId: made,
        ),
        tr('تم تحويل العرض إلى فاتورة.'),
        widget.onInvoiceCreated,
      );

  Future<void> _copy() async {
    await _run(() async {
      final copy = await widget.repository.copyQuotation(_d);
      if (!mounted) return;
      _notes.text = copy.notes;
      _applySaved(copy, tr('تم نسخ العرض برقم جديد.'));
    });
  }

  void _preview() {
    showPicPosDocPreview(
      context,
      title: tr('معاينة عرض سعر'),
      header: [
        (
          label: tr('العميل'),
          value: widget.lookups.customerOf(_d.customerId)?.name ?? '—'
        ),
        (label: tr('تاريخ العرض'), value: picposDocDate(_d.quotationDate)),
        if (_d.validityDate != null)
          (label: tr('صالح حتى'), value: picposDocDate(_d.validityDate!)),
      ],
      lines: _d.lines,
      totals: _d.totals,
      notes: _d.notes,
      currencyCode: _currencyCode(),
      density: _density,
    );
  }

  String _currencyCode() =>
      widget.lookups.currencyOf(_d.currencyId)?.code ?? 'JOD';

  String _statusText() {
    if (_d.status == QuotationStatus.approved) return tr('معتمد');
    if (_d.status == QuotationStatus.convertedToOrder) {
      return tr('محوَّل إلى طلب');
    }
    if (_d.status == QuotationStatus.converted) return tr('محوَّل إلى فاتورة');
    return tr('مسودة');
  }

  @override
  Widget build(BuildContext context) {
    final d = _density;
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.rtl,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              requestLeave(() => widget.onCancel?.call()),
        },
        child: Column(
          key: const Key('quotation_form'),
          children: [
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                final stacked = c.maxWidth < 900 * picposDocTextScale(context);
                return SingleChildScrollView(
                  padding: EdgeInsets.all(d.cellPad + 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _title(d),
                      SizedBox(height: d.gap + 2),
                      _headerCard(d),
                      SizedBox(height: d.gap + 2),
                      PicPosDocLinesCard(
                        lines: _d.lines,
                        totals: _d.totals,
                        products: widget.lookups.products,
                        density: d,
                        editable: _d.isEditable,
                        pricesIncludeTax: _d.pricesIncludeTax,
                        onChanged: (l) => _edit(_d.copyWith(lines: l)),
                      ),
                      SizedBox(height: d.gap + 2),
                      if (stacked) ...[
                        _termsCard(d),
                        SizedBox(height: d.gap + 2),
                        _notesCard(d),
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _termsCard(d)),
                            SizedBox(width: d.gap + 2),
                            Expanded(child: _notesCard(d)),
                          ],
                        ),
                    ],
                  ),
                );
              }),
            ),
            if (_message != null)
              Container(
                key: const Key('picpos_doc_message'),
                alignment: AlignmentDirectional.centerStart,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                child: Text(_message!,
                    style: TextStyle(
                        fontSize: d.fieldText,
                        fontWeight: FontWeight.w700,
                        color: context.picposSecondary)),
              ),
            PicPosDocTotalsBar(
              title: tr('ملخص العرض'),
              totals: _d.totals,
              density: d,
              currencyCode: _currencyCode(),
              taxLabel: _taxLabel(),
              actions: _actions(d),
            ),
          ],
        ),
      ),
    );
  }

  String _taxLabel() => widget.systemTaxRate > 0
      ? tr('ضريبة المبيعات ({rate}%)',
          {'rate': picposDocQty(widget.systemTaxRate)})
      : tr('ضريبة المبيعات');

  List<Widget> _actions(PicPosInvoiceDensity d) {
    final open = _d.isEditable && !_busy;
    final now = _now;
    return [
      PicPosDocButton(
        key: const Key('q_back'),
        density: d,
        label: tr('رجوع'),
        onPressed: () => requestLeave(() => widget.onCancel?.call()),
      ),
      PicPosDocButton(
        key: const Key('q_preview'),
        density: d,
        label: tr('معاينة'),
        icon: Icons.visibility_outlined,
        onPressed: _preview,
      ),
      if (_d.canConvertToSalesOrder(now))
        PicPosDocButton(
          key: const Key('q_to_order'),
          density: d,
          label: tr('تحويل إلى طلب بيع'),
          icon: Icons.shopping_cart_outlined,
          onPressed: _busy ? null : _toOrder,
        ),
      if (_d.canConvertToInvoice(now))
        PicPosDocButton(
          key: const Key('q_to_invoice'),
          density: d,
          label: tr('تحويل إلى فاتورة'),
          icon: Icons.receipt_long_outlined,
          onPressed: _busy ? null : _toInvoice,
        ),
      PicPosDocButton(
        key: const Key('q_copy'),
        density: d,
        label: tr('نسخ العرض'),
        icon: Icons.copy_all_outlined,
        onPressed: _busy || _d.lines.isEmpty ? null : _copy,
      ),
      PicPosDocButton(
        key: const Key('q_save_draft'),
        density: d,
        label: tr('حفظ كمسودة'),
        onPressed: open ? _saveDraft : null,
      ),
      PicPosDocButton(
        key: const Key('q_save_approve'),
        density: d,
        primary: true,
        label: tr('حفظ واعتماد'),
        icon: Icons.check,
        onPressed: open ? _saveAndApprove : null,
      ),
    ];
  }

  Widget _title(PicPosInvoiceDensity d) {
    final expired = _d.isExpiredAt(_now);
    return Row(children: [
      Text(
        _d.quotationNumber == null ? tr('عرض سعر جديد') : tr('عرض سعر'),
        style: TextStyle(fontSize: d.grandTotal + 3, fontWeight: FontWeight.w800),
      ),
      const SizedBox(width: 10),
      Container(
        key: const Key('q_status_chip'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: context.picposField,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(_statusText(),
            style: TextStyle(fontSize: d.fieldLabel, fontWeight: FontWeight.w700)),
      ),
      if (expired) ...[
        const SizedBox(width: 8),
        Text(tr('منتهي الصلاحية'),
            key: const Key('q_expired'),
            style: TextStyle(
                fontSize: d.fieldLabel,
                fontWeight: FontWeight.w700,
                color: Colors.red.shade700)),
      ],
    ]);
  }

  Widget _headerCard(PicPosInvoiceDensity d) {
    final l = widget.lookups;
    final editable = _d.isEditable;
    final scale = picposDocTextScale(context);
    return PicPosDocCard(
      key: const Key('q_header_card'),
      density: d,
      title: tr('بيانات العرض'),
      child: PicPosDocGrid(maxCols: 3, minColWidth: 200, children: [
        PicPosDocSpan(
          cols: 2,
          child: SizedBox(
          height: d.headerCellHeightAt(scale),
          child: PicPosPartySearchField(
            parties: l.customers,
            selected: l.customerOf(_d.customerId),
            label: tr('العميل'),
            hint: tr('ابحث بالاسم أو الهاتف'),
            pendingCredit: _d.totals.grandTotal,
            muted: context.picposMuted,
            fieldColor: context.picposField,
            textColor: null,
            onSelected: (id) =>
                editable ? _edit(_d.copyWith(customerId: id)) : null,
          ),
          ),
        ),
        PicPosDocField(
          density: d,
          readOnly: true,
          label: tr('رقم عرض السعر'),
          child: PicPosDocValue(
              _d.quotationNumber ?? tr('يُولَّد عند الحفظ'),
              density: d),
        ),
        PicPosDocField(
          density: d,
          label: tr('تاريخ العرض'),
          child: PicPosDocDatePick(
            density: d,
            value: _d.quotationDate,
            onPicked:
                editable ? (v) => _edit(_d.copyWith(quotationDate: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('صالح حتى'),
          child: PicPosDocDatePick(
            key: const Key('q_validity'),
            density: d,
            value: _d.validityDate,
            onPicked:
                editable ? (v) => _edit(_d.copyWith(validityDate: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('العملة'),
          child: PicPosDocDropdown<int>(
            key: const Key('q_currency'),
            density: d,
            value: _d.currencyId,
            items: [
              for (final c in l.currencies)
                DropdownMenuItem(
                    value: c.id, child: Text('${c.name} (${c.code})')),
            ],
            onChanged:
                editable ? (v) => _edit(_d.copyWith(currencyId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          isRequired: true,
          label: tr('المخزن'),
          child: PicPosDocDropdown<int>(
            key: const Key('q_warehouse'),
            density: d,
            value: _d.warehouseId,
            items: [
              for (final w in l.warehouses)
                DropdownMenuItem(value: w.id, child: Text(w.name)),
            ],
            onChanged:
                editable ? (v) => _edit(_d.copyWith(warehouseId: v)) : null,
          ),
        ),
      ]),
    );
  }

  Widget _termsCard(PicPosInvoiceDensity d) {
    final editable = _d.isEditable;
    return PicPosDocCard(
      key: const Key('q_terms_card'),
      density: d,
      title: tr('شروط العرض'),
      child: Column(children: [
        CheckboxListTile(
          key: const Key('q_valid_until_expiry'),
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          value: _d.pricesValidUntilExpiry,
          onChanged: editable
              ? (v) => _edit(_d.copyWith(pricesValidUntilExpiry: v ?? true))
              : null,
          title: Text(tr('الأسعار سارية حتى تاريخ الانتهاء.'),
              style: TextStyle(fontSize: d.fieldText)),
        ),
        // 🔴 لقطةُ إعداد النظام: مقفلٌ دائماً (onChanged = null).
        CheckboxListTile(
          key: const Key('q_prices_include_tax'),
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          value: _d.pricesIncludeTax,
          onChanged: null,
          title: Text(
              widget.systemTaxRate > 0
                  ? tr('الأسعار تشمل ضريبة المبيعات ({rate}%)',
                      {'rate': picposDocQty(widget.systemTaxRate)})
                  : tr('الأسعار تشمل ضريبة المبيعات'),
              style: TextStyle(fontSize: d.fieldText)),
          subtitle: Text(tr('من إعداد النظام ولا يُعدَّل لكل عرض'),
              style: TextStyle(
                  fontSize: d.fieldLabel, color: context.picposMuted)),
        ),
      ]),
    );
  }

  Widget _notesCard(PicPosInvoiceDensity d) => PicPosDocCard(
        density: d,
        title: tr('ملاحظات'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: context.picposField,
            border: Border.all(color: context.picposHairline),
            borderRadius: BorderRadius.circular(9),
          ),
          child: TextField(
            key: const Key('q_notes'),
            controller: _notes,
            enabled: _d.isEditable,
            minLines: 2,
            maxLines: 3,
            onChanged: (v) => _edit(_d.copyWith(notes: v)),
            style: TextStyle(fontSize: d.fieldText),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: tr('أدخل ملاحظات عرض السعر…'),
              hintStyle:
                  TextStyle(fontSize: d.fieldText, color: context.picposMuted),
            ),
          ),
        ),
      );
}
