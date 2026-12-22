// شاشةُ إدخال طلب البيع (ص٦ من تصميم الشركة) — PicPos، **غيرُ مربوطةٍ**
// بالتنقّل ولا بمسار حفظ (الربطُ في S6C.2): تعمل على
// [SalesOrderFormRepository] المجرَّدة وبياناتِ [PicPosDocLookups] النقيّة.
//
// المُعاد استعمالُه من الفاتورة: الكثافةُ المضغوطة، وبحثُ الأطراف النصّي،
// وبحثُ الأصناف والتقاطُ الماسح (في بطاقة الأسطر)، وحارسُ الشاشة المتّسخة.
// والحسابُ كلُّه في `SalesOrderDraft.totals` (الدالة المشتركة).
//
// قرارات المالك: التحويلُ من «معتمد» فقط (اعتماد وتحويل لمن يملك الصلاحيتين)،
// الطلبُ لا يحجز المخزون ولا ينتج حركةً (قرار الشركة 24/11/2026)، سببُ الإلغاء
// يُجمَع هنا ويُسجَّل في سجلّ النشاط عبر المنفذ (س-1)، والصلاحياتُ معاملاتٌ
// واجهةٌ فقط (س-7): بلا صلاحية ⇒ الزرُّ غيرُ موجود.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/navigation/dirty_screens_registry.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/sales_document_line.dart';
import '../../domain/models/sales_order_display_status.dart';
import '../../domain/models/sales_order_draft.dart';
import '../../domain/models/sales_order_flow.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../invoice_form_picpos/picpos_party_search_field.dart';
import '../picpos_shell/picpos_surface.dart';
import 'picpos_doc_bar.dart';
import 'picpos_doc_blockers.dart';
import 'picpos_doc_conversion.dart';
import 'picpos_doc_dialogs.dart';
import 'picpos_doc_flow_strip.dart';
import 'picpos_doc_header.dart';
import 'picpos_doc_issue_text.dart';
import 'picpos_doc_lines_card.dart';
import 'picpos_doc_lookups.dart';
import 'picpos_doc_widgets.dart';
import 'sales_order_form_repository.dart';

part 'sales_order_form_cards.dart';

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
    this.onOpenQuotation,
    this.onOpenInvoice,
    this.canApprove = true,
    this.canConvert = true,
    this.canCancel = true,
    this.canEdit = true,
  });

  final SalesOrderFormRepository repository;
  final PicPosDocLookups lookups;
  final SalesOrderDraft initial;
  final bool touchMode;
  final DirtyScreensRegistry? dirtyRegistry;
  final VoidCallback? onCancel;
  final ValueChanged<int>? onInvoiceCreated;

  /// فتحُ عرض المصدر / الفاتورة الناتجة (معرّفٌ) — بلا استدعاءٍ يبقى الرقمُ نصاً.
  final ValueChanged<int>? onOpenQuotation;
  final ValueChanged<int>? onOpenInvoice;

  /// صلاحياتُ الواجهة (س-7): `sales_orders_approve` / التحويل / `sales_orders_delete`
  /// / التعديل. بلا صلاحيةٍ ⇒ الزرُّ غيرُ موجود. (أكوادُها تُضاف في بيانات الصلاحيات لاحقاً.)
  final bool canApprove;
  final bool canConvert;
  final bool canCancel;
  final bool canEdit;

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
  final _lines = GlobalKey<PicPosDocLinesCardState>();
  bool _touched = false;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  PicPosInvoiceDensity get _density =>
      PicPosInvoiceDensity.of(touchMode: widget.touchMode);

  @override
  DirtyScreensRegistry? get dirtyRegistry => widget.dirtyRegistry;
  @override
  int get dirtyScreenIndex => kSalesOrderFormDirtyScreenIndex;
  @override
  bool get docHasUnsavedData => _touched;

  bool get _editable => _d.isEditable && widget.canEdit;
  int get _digits => widget.lookups.moneyDigitsOf(_d.currencyId);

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

  /// موانعُ الإجراء: المسودةُ تقبل بلا أسطر ولا طريقة دفع، والاعتمادُ يشترط الكلّ.
  List<SalesDocumentIssue> _blockers({required bool approve}) =>
      _d.issuesFor(approve: approve);

  /// **كلُّ** الأسباب نصاً (بلا تكرار) — لا الأولُ وحده.
  String _allReasons(List<SalesDocumentIssue> b) =>
      {for (final i in b) picposDocIssueText(i)}.join(' ');

  void _say(String m, {bool error = false}) => setState(() {
        _message = m;
        _messageIsError = error;
      });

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
      if (mounted) _say(picposDocErrorText(e), error: true);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _gate({required bool approve}) {
    final b = _blockers(approve: approve);
    if (b.isEmpty) return true;
    _say(_allReasons(b), error: true);
    return false;
  }

  Future<void> _saveDraft() async {
    if (!_gate(approve: false)) return;
    await _run(() async {
      final saved = await widget.repository.saveDraft(_d);
      if (!mounted) return;
      setState(() => _d = saved);
      _say(tr('تم حفظ المسودة.'));
      markDocSaved();
    });
  }

  Future<void> _approve() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      final saved = await widget.repository.approve(_d);
      if (!mounted) return;
      setState(() => _d = saved);
      _say(tr('تم اعتماد الطلب.'));
      markDocSaved();
    });
  }

  /// يحوّل الطلبَ المعتمد المحفوظ [cur] إلى فاتورة.
  Future<void> _convertSaved(SalesOrderDraft cur) async {
    final id = cur.id;
    if (id == null) return;
    final invoiceId = await widget.repository.convertToInvoice(id);
    String? number;
    try {
      number = await widget.repository.invoiceNumberOf(invoiceId);
    } catch (_) {
      number = null;
    }
    if (!mounted) return;
    setState(() {
      _d = cur.copyWith(
          status: 'delivered',
          convertedToInvoiceId: invoiceId,
          convertedToInvoiceNumber: number);
    });
    _say(tr('تم تحويل الطلب إلى فاتورة.'));
    markDocSaved();
    widget.onInvoiceCreated?.call(invoiceId);
  }

  Future<void> _convert() async {
    if (!_d.canConvertToInvoice) return;
    await _run(() => _convertSaved(_d));
  }

  /// P3-ج2: «تحويل جزئي» — يختار المستخدمُ كمياتٍ (≤ المتبقّي) فتُنشأ فاتورةٌ بها
  /// فقط؛ delivered فقط إن غُطّيت كلُّ الأسطر وإلا يبقى الطلبُ معتمداً.
  Future<void> _convertPartial() async {
    final id = _d.id;
    if (id == null || !_d.canConvertPartially) return;
    final picked = await showPicPosPartialConvertDialog(context,
        title: tr('تحويل جزئي إلى فاتورة'), lines: _d.lines);
    if (picked == null || !mounted) return;
    await _run(() async {
      final invoiceId = await widget.repository.convertPartially(id, picked);
      if (!mounted) return;
      final lines = [
        for (final l in _d.lines)
          picked.containsKey(l.lineId)
              ? l.copyWith(convertedQty: l.convertedQty + picked[l.lineId]!)
              : l,
      ];
      final covered = lines.every((l) => l.remainingQty <= 0);
      setState(() {
        _d = _d.copyWith(
            lines: lines,
            status: covered ? 'delivered' : _d.status,
            convertedToInvoiceId: invoiceId);
      });
      _say(covered
          ? tr('تم تحويل كامل الطلب إلى فواتير.')
          : tr('تم إنشاء فاتورة بالكميات المحددة؛ الطلب محوَّل جزئياً.'));
      markDocSaved();
      widget.onInvoiceCreated?.call(invoiceId);
    });
  }

  /// «اعتماد وتحويل»: لمن يملك الصلاحيتين.
  Future<void> _approveAndConvert() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      final saved = await widget.repository.approve(_d);
      if (!mounted) return;
      setState(() => _d = saved);
      await _convertSaved(saved);
    });
  }

  Future<void> _cancel() async {
    final reason =
        await showPicPosCancelDialog(context, title: tr('إلغاء طلب البيع'));
    if (reason == null || !mounted) return;
    await _run(() async {
      final saved = await widget.repository.cancel(_d, reason);
      if (!mounted) return;
      setState(() => _d = saved.copyWith(
          status: 'cancelled', cancelReason: saved.cancelReason ?? reason));
      _say(tr('تم إلغاء الطلب.'));
      markDocSaved();
    });
  }

  /// قفلُ المخزن بعد أول سطر: التغييرُ يمسح الأسطر بتأكيد.
  Future<void> _changeWarehouse() async {
    final ok = await showPicPosConfirmDialog(
      context,
      title: tr('تغيير المخزن'),
      body: tr('سيُمسح كل ما في الأصناف (الأسعار والكميات تتبع المخزن). هل تتابع؟'),
      confirmLabel: tr('تغيير ومسح الأصناف'),
    );
    if (ok && mounted) _edit(_d.copyWith(lines: const []));
  }

  /// F9: الإجراءُ الرئيسيّ، وإن تعذّر فملخّصُ أسبابه.
  void _onF9() {
    if (_busy) return;
    if (_d.isEditable && widget.canEdit && widget.canApprove) {
      if (_gate(approve: true)) _approve();
    } else if (_d.canConvertToInvoice && widget.canConvert) {
      _convert();
    }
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
      moneyDigits: _digits,
    );
  }

  String _currencyCode() =>
      widget.lookups.currencyOf(_d.currencyId)?.code ?? 'JOD';

  String _typeText() => _d.orderType == SalesOrderType.direct
      ? tr('مباشر')
      : tr('من عرض سعر');

  String _statusText() {
    final s = _d.stage;
    // P3-ج3: الملغى الذي فُوتر بعضُه «مفوتر جزئياً» (الدالةُ النقيّة الواحدة).
    if (_d.displayStatus == SalesOrderDisplayStatus.cancelledPartiallyInvoiced) {
      return tr('مفوتر جزئياً');
    }
    if (_d.isPartiallyInvoiced) return tr('محوَّل جزئياً');
    if (s == SalesOrderStage.confirmed) return tr('معتمد');
    if (s == SalesOrderStage.invoiced) return tr('محوَّل إلى فاتورة');
    if (s == SalesOrderStage.cancelled) return tr('ملغى');
    return tr('مسودة');
  }

  @override
  Widget build(BuildContext context) {
    final d = _density;
    final scale = picposDocTextScale(context);
    final approveIssues = _editable && widget.canApprove
        ? _blockers(approve: true)
        : const <SalesDocumentIssue>[];
    final shown = _editable ? _blockers(approve: widget.canApprove) : const <SalesDocumentIssue>[];
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.rtl,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              requestLeave(() => widget.onCancel?.call()),
          const SingleActivator(LogicalKeyboardKey.f2): () =>
              _lines.currentState?.focusSearch(),
          const SingleActivator(LogicalKeyboardKey.f9): _onF9,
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
                      PicPosDocTitleRow(
                        title: _d.orderNumber == null
                            ? tr('طلب بيع جديد')
                            : tr('طلب بيع'),
                        status: _statusText(),
                        statusKey: const Key('so_status_chip'),
                        density: d,
                      ),
                      if (_d.sourceQuotationId != null) ...[
                        SizedBox(height: d.gap),
                        PicPosDocFlowStrip(
                          density: d,
                          quotationNumber: _d.sourceQuotationNumber ??
                              '#${_d.sourceQuotationId}',
                          currentStatus: _statusText(),
                          invoiceNumber: _d.convertedToInvoiceId == null
                              ? null
                              : (_d.convertedToInvoiceNumber ??
                                  '#${_d.convertedToInvoiceId}'),
                          onOpenQuotation: widget.onOpenQuotation == null
                              ? null
                              : () => widget
                                  .onOpenQuotation!(_d.sourceQuotationId!),
                          onOpenInvoice: widget.onOpenInvoice == null ||
                                  _d.convertedToInvoiceId == null
                              ? null
                              : () => widget
                                  .onOpenInvoice!(_d.convertedToInvoiceId!),
                        ),
                      ],
                      if (_d.stage == SalesOrderStage.cancelled) ...[
                        SizedBox(height: d.gap),
                        PicPosDocCancelBanner(
                            key: const Key('so_cancel_banner'),
                            reason: _d.cancelReason,
                            density: d),
                      ],
                      if (_d.stage == SalesOrderStage.invoiced &&
                          _d.sourceQuotationId == null &&
                          _d.convertedToInvoiceId != null) ...[
                        SizedBox(height: d.gap),
                        Row(children: [
                          Text('${tr('فاتورة المبيعات')}: ',
                              style: TextStyle(fontSize: d.fieldText)),
                          KeyedSubtree(
                            key: const Key('so_flow_invoice'),
                            child: PicPosDocLink(
                              text: _d.convertedToInvoiceNumber ??
                                  '#${_d.convertedToInvoiceId}',
                              density: d,
                              onOpen: widget.onOpenInvoice == null
                                  ? null
                                  : () => widget
                                      .onOpenInvoice!(_d.convertedToInvoiceId!),
                            ),
                          ),
                        ]),
                      ],
                      SizedBox(height: d.gap + 2),
                      if (stacked) ...[
                        _customerCard(d, c.maxWidth, shown),
                        SizedBox(height: d.gap + 2),
                        _orderCard(d, c.maxWidth, shown),
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                flex: 3,
                                child: _customerCard(d, c.maxWidth * .6, shown)),
                            SizedBox(width: d.gap + 2),
                            Expanded(
                                flex: 2,
                                child: _orderCard(d, c.maxWidth * .4, shown)),
                          ],
                        ),
                      SizedBox(height: d.gap + 2),
                      PicPosDocLinesCard(
                        key: _lines,
                        lines: _d.lines,
                        totals: _d.totals,
                        products: widget.lookups.products,
                        density: d,
                        editable: _editable,
                        pricesIncludeTax: _d.pricesIncludeTax,
                        moneyDigits: _digits,
                        errorText: picposDocNoteFor(shown, PicPosDocFieldId.lines),
                        onChanged: (l) => _edit(_d.copyWith(lines: l)),
                      ),
                      if (_d.id != null &&
                          _d.stage != SalesOrderStage.draft &&
                          _d.lines.any((l) => l.lineId != null)) ...[
                        SizedBox(height: d.gap + 2),
                        PicPosDocConversionCard(
                            lines: _d.lines,
                            density: d,
                            convertedLabel: tr('المفوتر')),
                      ],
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
                        color: _messageIsError
                            ? AppColors.error
                            : context.picposSecondary)),
              ),
            PicPosDocBlockersSummary(
              density: d,
              reasons: [
                for (final t in {
                  for (final i in approveIssues) picposDocIssueText(i)
                })
                  t,
              ],
            ),
            PicPosDocTotalsBar(
              totals: _d.totals,
              density: d,
              currencyCode: _currencyCode(),
              taxLabel: tr('الضريبة'),
              moneyDigits: _digits,
              actions: _actions(d, approveIssues.isEmpty),
            ),
          ],
        ),
      ),
    );
  }

  /// أزرارُ الحالة: بلا صلاحيةٍ ⇒ الزرُّ غيرُ موجود، وزرٌّ رئيسيٌّ واحد.
  List<Widget> _actions(PicPosInvoiceDensity d, bool approveReady) {
    final st = _d.stage;
    final draft = st == SalesOrderStage.draft;
    final canSave = draft && widget.canEdit;
    final canApprove = draft && widget.canEdit && widget.canApprove;
    final canApproveConvert = canApprove && widget.canConvert;
    final canConvert = _d.canConvertToInvoice && widget.canConvert;
    final canCancel = _d.id != null &&
        widget.canCancel &&
        (st == SalesOrderStage.draft || st == SalesOrderStage.confirmed);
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
      if (canCancel)
        PicPosDocButton(
          key: const Key('so_cancel'),
          density: d,
          label: tr('إلغاء الطلب'),
          icon: Icons.block,
          onPressed: _busy ? null : _cancel,
        ),
      if (canSave)
        PicPosDocButton(
          key: const Key('so_save_draft'),
          density: d,
          primary: !canApprove,
          label: tr('حفظ كمسودة'),
          onPressed: _busy ? null : _saveDraft,
        ),
      if (canApproveConvert)
        PicPosDocButton(
          key: const Key('so_approve_convert'),
          density: d,
          label: tr('اعتماد وتحويل'),
          icon: Icons.receipt_long_outlined,
          onPressed: _busy || !approveReady ? null : _approveAndConvert,
        ),
      if (canApprove)
        PicPosDocButton(
          key: const Key('so_approve'),
          density: d,
          primary: true,
          label: tr('اعتماد طلب البيع'),
          icon: Icons.check,
          onPressed: _busy || !approveReady ? null : _approve,
        ),
      if (_d.canConvertPartially && widget.canConvert)
        PicPosDocButton(
          key: const Key('so_convert_partial'),
          density: d,
          label: tr('تحويل جزئي'),
          icon: Icons.call_split,
          onPressed: _busy ? null : _convertPartial,
        ),
      if (canConvert)
        PicPosDocButton(
          key: const Key('so_convert_invoice'),
          density: d,
          primary: true,
          label: tr('تحويل إلى فاتورة'),
          icon: Icons.receipt_long_outlined,
          onPressed: _busy ? null : _convert,
        ),
    ];
  }
}