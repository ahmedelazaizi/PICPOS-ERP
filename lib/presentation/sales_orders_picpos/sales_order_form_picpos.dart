// شاشةُ إدخال طلب البيع (ص٦ من تصميم الشركة) — PicPos، **غيرُ مربوطةٍ**
// بالتنقّل ولا بمسار حفظ (الربطُ في S6C.2): تعمل على
// [SalesOrderFormRepository] المجرَّدة وبياناتِ [PicPosDocLookups] النقيّة.
//
// المُعاد استعمالُه من الفاتورة: الكثافةُ المضغوطة، وبحثُ الأطراف النصّي،
// وبحثُ الأصناف والتقاطُ الماسح (في بطاقة الأسطر)، وحارسُ الشاشة المتّسخة.
// والحسابُ كلُّه في `SalesOrderDraft.totals` (الدالة المشتركة).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n/tr.dart';
import '../../core/navigation/dirty_screens_registry.dart';
import '../../domain/models/sales_document_line.dart';
import '../../domain/models/sales_order_draft.dart';
import '../../domain/models/sales_order_flow.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../invoice_form_picpos/picpos_party_search_field.dart';
import '../picpos_shell/picpos_surface.dart';
import 'picpos_doc_bar.dart';
import 'picpos_doc_issue_text.dart';
import 'picpos_doc_lines_card.dart';
import 'picpos_doc_lookups.dart';
import 'picpos_doc_widgets.dart';
import 'sales_order_form_repository.dart';

/// فهرسٌ رمزيٌّ لشاشة طلب البيع في [DirtyScreensRegistry].
const int kSalesOrderFormDirtyScreenIndex = -7010;

class SalesOrderFormPicpos extends StatefulWidget {
  const SalesOrderFormPicpos({
    super.key,
    required this.repository,
    required this.lookups,
    required this.initial,
    this.touchMode = false,
    this.dirtyRegistry,
    this.onCancel,
    this.onInvoiceCreated,
  });

  final SalesOrderFormRepository repository;
  final PicPosDocLookups lookups;
  final SalesOrderDraft initial;
  final bool touchMode;
  final DirtyScreensRegistry? dirtyRegistry;
  final VoidCallback? onCancel;
  final ValueChanged<int>? onInvoiceCreated;

  @override
  State<SalesOrderFormPicpos> createState() => _SalesOrderFormPicposState();
}

class _SalesOrderFormPicposState extends State<SalesOrderFormPicpos>
    with PicPosDocDirtyGuard<SalesOrderFormPicpos> {
  late SalesOrderDraft _d = widget.initial
      .withNewTaxSnapshot(widget.lookups.systemPricesIncludeTax);
  late final _address = TextEditingController(text: widget.initial.deliveryAddress);
  late final _ref = TextEditingController(text: widget.initial.customerRef);
  late final _notes = TextEditingController(text: widget.initial.notes);
  bool _touched = false;
  bool _busy = false;
  String? _message;

  PicPosInvoiceDensity get _density =>
      PicPosInvoiceDensity.of(touchMode: widget.touchMode);

  @override
  DirtyScreensRegistry? get dirtyRegistry => widget.dirtyRegistry;
  @override
  int get dirtyScreenIndex => kSalesOrderFormDirtyScreenIndex;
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
    _address.dispose();
    _ref.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _edit(SalesOrderDraft next) {
    setState(() {
      _d = next;
      _touched = true;
      _message = null;
    });
    markDocEdited();
  }

  /// موانعُ الإجراء: المسودةُ تقبل بلا أسطر، والاعتمادُ يشترط الكلّ.
  List<SalesDocumentIssue> _blockers({required bool approve}) => [
        for (final i in _d.validate())
          if (approve || i != SalesDocumentIssue.noLines) i,
      ];

  Future<bool> _run(Future<void> Function() job) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await job();
      return true;
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _gate({required bool approve}) {
    final b = _blockers(approve: approve);
    if (b.isEmpty) return true;
    setState(() => _message = picposDocIssueText(b.first));
    return false;
  }

  Future<void> _saveDraft() async {
    if (!_gate(approve: false)) return;
    await _run(() async {
      final saved = await widget.repository.saveDraft(_d);
      if (!mounted) return;
      setState(() {
        _d = saved;
        _message = tr('تم حفظ المسودة.');
      });
      markDocSaved();
    });
  }

  Future<void> _approve() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      final saved = await widget.repository.approve(_d);
      if (!mounted) return;
      setState(() {
        _d = saved;
        _message = tr('تم اعتماد الطلب.');
      });
      markDocSaved();
    });
  }

  Future<void> _convert() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      var cur = _d;
      if (cur.id == null || docIsDirty) {
        cur = await widget.repository.saveDraft(cur);
      }
      final id = cur.id;
      if (id == null) return;
      final invoiceId = await widget.repository.convertToInvoice(id);
      if (!mounted) return;
      setState(() {
        _d = cur.copyWith(status: 'delivered', convertedToInvoiceId: invoiceId);
        _message = tr('تم تحويل الطلب إلى فاتورة.');
      });
      markDocSaved();
      widget.onInvoiceCreated?.call(invoiceId);
    });
  }

  void _preview() {
    final d = _density;
    showPicPosDocPreview(
      context,
      title: tr('معاينة طلب بيع'),
      header: [
        (label: tr('العميل'), value: widget.lookups.customerOf(_d.customerId)?.name ?? '—'),
        (label: tr('نوع الطلب'), value: _typeText()),
        (label: tr('تاريخ الطلب'), value: picposDocDate(_d.orderDate)),
        if (_d.expectedDate != null)
          (label: tr('موعد التسليم المتوقع'), value: picposDocDate(_d.expectedDate!)),
      ],
      lines: _d.lines,
      totals: _d.totals,
      notes: _d.notes,
      currencyCode: _currencyCode(),
      density: d,
    );
  }

  String _currencyCode() =>
      widget.lookups.currencyOf(_d.currencyId)?.code ?? 'JOD';

  String _typeText() => _d.orderType == SalesOrderType.direct
      ? tr('مباشر')
      : tr('من عرض سعر');

  String _statusText() {
    final s = _d.stage;
    if (s == SalesOrderStage.confirmed) return tr('مؤكد');
    if (s == SalesOrderStage.invoiced) return tr('مفوتر');
    if (s == SalesOrderStage.cancelled) return tr('ملغي');
    return tr('مسودة');
  }

  @override
  Widget build(BuildContext context) {
    final d = _density;
    final scale = picposDocTextScale(context);
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.rtl,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              requestLeave(() => widget.onCancel?.call()),
        },
        child: Column(
          key: const Key('sales_order_form'),
          children: [
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                final stacked = picPosHeaderIsThreeColumns(c.maxWidth, scale);
                return SingleChildScrollView(
                  padding: EdgeInsets.all(d.cellPad + 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _title(d),
                      SizedBox(height: d.gap + 2),
                      if (stacked) ...[
                        _customerCard(d, c.maxWidth),
                        SizedBox(height: d.gap + 2),
                        _orderCard(d, c.maxWidth),
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: _customerCard(d, c.maxWidth * .6)),
                            SizedBox(width: d.gap + 2),
                            Expanded(flex: 2, child: _orderCard(d, c.maxWidth * .4)),
                          ],
                        ),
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
                      _notesCard(d),
                    ],
                  ),
                );
              }),
            ),
            if (_message != null)
              Container(
                key: const Key('picpos_doc_message'),
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                child: Text(_message!,
                    style: TextStyle(
                        fontSize: d.fieldText,
                        fontWeight: FontWeight.w700,
                        color: context.picposSecondary)),
              ),
            PicPosDocTotalsBar(
              totals: _d.totals,
              density: d,
              currencyCode: _currencyCode(),
              taxLabel: tr('الضريبة'),
              actions: _actions(d),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions(PicPosInvoiceDensity d) {
    final editable = _d.isEditable && !_busy;
    return [
      PicPosDocButton(
        key: const Key('so_back'),
        density: d,
        label: tr('رجوع'),
        onPressed: () => requestLeave(() => widget.onCancel?.call()),
      ),
      PicPosDocButton(
        key: const Key('so_preview'),
        density: d,
        label: tr('معاينة'),
        icon: Icons.visibility_outlined,
        onPressed: _preview,
      ),
      if (_d.canConvertToInvoice)
        PicPosDocButton(
          key: const Key('so_convert_invoice'),
          density: d,
          label: tr('تحويل إلى فاتورة'),
          icon: Icons.receipt_long_outlined,
          onPressed: _busy ? null : _convert,
        ),
      PicPosDocButton(
        key: const Key('so_save_draft'),
        density: d,
        label: tr('حفظ كمسودة'),
        onPressed: editable ? _saveDraft : null,
      ),
      PicPosDocButton(
        key: const Key('so_approve'),
        density: d,
        primary: true,
        label: tr('اعتماد طلب البيع'),
        icon: Icons.check,
        onPressed: editable ? _approve : null,
      ),
    ];
  }

  Widget _title(PicPosInvoiceDensity d) => Row(
        children: [
          Text(
            _d.orderNumber == null ? tr('طلب بيع جديد') : tr('طلب بيع'),
            style: TextStyle(fontSize: d.grandTotal + 3, fontWeight: FontWeight.w800),
          ),
          const SizedBox(width: 10),
          Container(
            key: const Key('so_status_chip'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: context.picposField,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(_statusText(),
                style: TextStyle(fontSize: d.fieldLabel, fontWeight: FontWeight.w700)),
          ),
        ],
      );

  Widget _customerCard(PicPosInvoiceDensity d, double w) {
    final l = widget.lookups;
    final editable = _d.isEditable;
    final scale = picposDocTextScale(context);
    return PicPosDocCard(
      key: const Key('so_customer_card'),
      density: d,
      title: tr('بيانات العميل وشروط البيع'),
      child: PicPosDocGrid(minColWidth: 200, children: [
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
            onSelected: (id) => editable ? _edit(_d.copyWith(customerId: id)) : null,
          ),
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('مندوب المبيعات'),
          child: PicPosDocDropdown<int>(
            key: const Key('so_rep'),
            density: d,
            value: _d.repEmployeeId,
            items: [for (final r in l.reps) DropdownMenuItem(value: r.id, child: Text(r.name))],
            onChanged: editable ? (v) => _edit(_d.copyWith(repEmployeeId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('طريقة الدفع'),
          child: PicPosDocDropdown<String>(
            key: const Key('so_payment'),
            density: d,
            value: _d.paymentMethod,
            items: [
              DropdownMenuItem(value: 'cash', child: Text(tr('نقدي'))),
              DropdownMenuItem(value: 'credit', child: Text(tr('آجل'))),
              DropdownMenuItem(value: 'bank', child: Text(tr('بنكي'))),
              DropdownMenuItem(value: 'click', child: Text(tr('كليك'))),
            ],
            onChanged: editable ? (v) => _edit(_d.copyWith(paymentMethod: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('عملة الطلب'),
          child: PicPosDocDropdown<int>(
            key: const Key('so_currency'),
            density: d,
            value: _d.currencyId,
            items: [
              for (final c in l.currencies)
                DropdownMenuItem(value: c.id, child: Text('${c.name} (${c.code})')),
            ],
            onChanged: editable ? (v) => _edit(_d.copyWith(currencyId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('سعر البيع'),
          child: PicPosDocDropdown<int>(
            key: const Key('so_price_list'),
            density: d,
            value: _d.priceListId,
            items: [for (final p in l.priceLists) DropdownMenuItem(value: p.id, child: Text(p.name))],
            onChanged: editable ? (v) => _edit(_d.copyWith(priceListId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('شروط التسليم'),
          child: PicPosDocDropdown<String>(
            key: const Key('so_delivery_terms'),
            density: d,
            value: _d.deliveryTerms,
            items: [
              DropdownMenuItem(
                  value: SalesOrderDeliveryTerms.warehousePickup,
                  child: Text(tr('تسليم من المستودع'))),
              DropdownMenuItem(
                  value: SalesOrderDeliveryTerms.deliverToCustomer,
                  child: Text(tr('توصيل إلى العميل'))),
            ],
            onChanged: editable ? (v) => _edit(_d.copyWith(deliveryTerms: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('عنوان التسليم'),
          child: PicPosDocTextInput(
            key: const Key('so_address'),
            density: d,
            controller: _address,
            enabled: editable,
            hint: tr('أدخل عنوان التسليم'),
            onChanged: (v) => _edit(_d.copyWith(deliveryAddress: v)),
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('مرجع العميل (اختياري)'),
          child: PicPosDocTextInput(
            key: const Key('so_customer_ref'),
            density: d,
            controller: _ref,
            enabled: editable,
            maxLength: 100,
            hint: tr('أدخل مرجع الطلب'),
            onChanged: (v) => _edit(_d.copyWith(customerRef: v)),
          ),
        ),
      ]),
    );
  }

  Widget _orderCard(PicPosInvoiceDensity d, double w) {
    final l = widget.lookups;
    final editable = _d.isEditable;
    final wh = l.warehouseOf(_d.warehouseId);
    return PicPosDocCard(
      key: const Key('so_order_card'),
      density: d,
      title: tr('بيانات الطلب'),
      child: PicPosDocGrid(maxCols: 2, minColWidth: 150, children: [
        PicPosDocField(
          density: d,
          readOnly: true,
          label: tr('رقم الطلب'),
          child: PicPosDocValue(_d.orderNumber ?? tr('يُولَّد عند الحفظ'), density: d),
        ),
        PicPosDocField(
          density: d,
          label: tr('تاريخ الطلب'),
          child: PicPosDocDatePick(
            density: d,
            value: _d.orderDate,
            onPicked: editable ? (v) => _edit(_d.copyWith(orderDate: v)) : null,
          ),
        ),
        // «نوع الطلب» بلا عمود: مشتقٌّ من رابط عرض السعر (قرار المالك).
        PicPosDocField(
          key: const Key('so_order_type'),
          density: d,
          readOnly: true,
          label: tr('نوع الطلب'),
          child: PicPosDocValue(_typeText(), density: d),
        ),
        PicPosDocField(
          density: d,
          readOnly: true,
          label: tr('الفرع'),
          child: PicPosDocValue(wh?.branchName ?? '—', density: d),
        ),
        PicPosDocField(
          density: d,
          isRequired: true,
          label: tr('المخزن'),
          child: PicPosDocDropdown<int>(
            key: const Key('so_warehouse'),
            density: d,
            value: _d.warehouseId,
            items: [for (final w in l.warehouses) DropdownMenuItem(value: w.id, child: Text(w.name))],
            onChanged: editable ? (v) => _edit(_d.copyWith(warehouseId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('موعد التسليم المتوقع'),
          child: PicPosDocDatePick(
            key: const Key('so_expected'),
            density: d,
            value: _d.expectedDate,
            onPicked: editable ? (v) => _edit(_d.copyWith(expectedDate: v)) : null,
          ),
        ),
      ]),
    );
  }

  Widget _notesCard(PicPosInvoiceDensity d) => PicPosDocCard(
        density: d,
        title: tr('ملاحظات الطلب'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: context.picposField,
            border: Border.all(color: context.picposHairline),
            borderRadius: BorderRadius.circular(9),
          ),
          child: TextField(
            key: const Key('so_notes'),
            controller: _notes,
            enabled: _d.isEditable,
            minLines: 2,
            maxLines: 3,
            onChanged: (v) => _edit(_d.copyWith(notes: v)),
            style: TextStyle(fontSize: d.fieldText),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: tr('أضف ملاحظات الطلب…'),
              hintStyle: TextStyle(fontSize: d.fieldText, color: context.picposMuted),
            ),
          ),
        ),
      );
}
