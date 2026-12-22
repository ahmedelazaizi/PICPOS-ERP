// شاشةُ إدخال عرض السعر الكامل (ص٨ من تصميم الشركة) — PicPos، **غيرُ مربوطةٍ**
// بالتنقّل ولا بمسار حفظ (الربطُ في S6C.3): تعمل على
// [QuotationFormRepository] المجرَّدة و[PicPosDocLookups] النقيّة.
//
// 🔴 قرارُ المالك: مربعُ «الأسعار تشمل ضريبة المبيعات» **يعرض إعدادَ النظام
// ويحفظه لقطةً ولا يُعدَّل لكل عرض** — فهو مقفلٌ (`onChanged: null`) وقيمتُه
// من `QuotationDraft.pricesIncludeTax` (لقطةٌ تُثبَّت عند الإنشاء)، وتعليقُه
// حالةٌ نصيةٌ صريحة «غير شاملة/شاملة للضريبة — من إعداد النظام».
// والتحويلُ من «معتمد» فقط (زر «اعتماد وتحويل» لمن يملك الصلاحيتين)، وسببُ
// الإلغاء يُجمَع هنا ويُسجَّل في سجلّ النشاط عبر المنفذ.
//
// الأسطرُ والشريطُ السفليُّ والحارسُ والكثافةُ من لبنات
// `sales_orders_picpos` المشتركة (لا نسخةَ موازية).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/navigation/dirty_screens_registry.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/quotation_draft.dart';
import '../../domain/models/sales_document_line.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../invoice_form_picpos/picpos_party_search_field.dart';
import '../picpos_shell/picpos_surface.dart';
import '../sales_orders_picpos/picpos_doc_bar.dart';
import '../sales_orders_picpos/picpos_doc_blockers.dart';
import '../sales_orders_picpos/picpos_doc_conversion.dart';
import '../sales_orders_picpos/picpos_doc_dialogs.dart';
import '../sales_orders_picpos/picpos_doc_flow_strip.dart';
import '../sales_orders_picpos/picpos_doc_header.dart';
import '../sales_orders_picpos/picpos_doc_issue_text.dart';
import '../sales_orders_picpos/picpos_doc_lines_card.dart';
import '../sales_orders_picpos/picpos_doc_lookups.dart';
import '../sales_orders_picpos/picpos_doc_widgets.dart';
import 'quotation_form_repository.dart';

part 'quotation_form_cards.dart';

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
    this.onOpenSalesOrder,
    this.onOpenInvoice,
    this.canApprove = true,
    this.canConvert = true,
    this.canCancel = true,
    this.canEdit = true,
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

  /// فتحُ الطلب/الفاتورة الناتجين (معرّفٌ). بلا استدعاءٍ يبقى الرقمُ نصاً.
  final ValueChanged<int>? onOpenSalesOrder;
  final ValueChanged<int>? onOpenInvoice;

  /// صلاحياتُ الواجهة (س-7): اعتمادُ العرض وإلغاؤه تحت `quotes_manage`.
  /// بلا صلاحيةٍ ⇒ الزرُّ غيرُ موجود.
  final bool canApprove;
  final bool canConvert;
  final bool canCancel;
  final bool canEdit;

  @override
  State<QuotationFormPicpos> createState() => _QuotationFormPicposState();
}

class _QuotationFormPicposState extends State<QuotationFormPicpos>
    with PicPosDocDirtyGuard<QuotationFormPicpos> {
  late QuotationDraft _d = widget.initial
      .withNewTaxSnapshot(widget.lookups.systemPricesIncludeTax);
  late final _notes = TextEditingController(text: widget.initial.notes);
  late final _ref = TextEditingController(text: widget.initial.customerRef);
  final _lines = GlobalKey<PicPosDocLinesCardState>();
  bool _touched = false;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  PicPosInvoiceDensity get _density =>
      PicPosInvoiceDensity.of(touchMode: widget.touchMode);
  DateTime get _now => (widget.clock ?? DateTime.now)();
  bool get _editable => _d.isEditable && widget.canEdit;
  int get _digits => widget.lookups.moneyDigitsOf(_d.currencyId);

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
    _ref.dispose();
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

  void _say(String m, {bool error = false}) => setState(() {
        _message = m;
        _messageIsError = error;
      });

  /// **كلُّ** الأسباب نصاً (بلا تكرار) — لا الأولُ وحده.
  String _allReasons(List<SalesDocumentIssue> b) =>
      {for (final i in b) picposDocIssueText(i)}.join(' ');

  bool _gate({required bool approve}) {
    final b = _d.issuesFor(approve: approve);
    if (b.isEmpty) return true;
    _say(_allReasons(b), error: true);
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
      if (mounted) _say(picposDocErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applySaved(QuotationDraft saved, String message) {
    setState(() => _d = saved);
    _say(message);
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

  /// يحوّل العرضَ المحفوظ [cur] إلى طلب بيع ويقرأ رقمَه للعرض والفتح.
  Future<void> _toOrderSaved(QuotationDraft cur) async {
    final id = cur.id;
    if (id == null) return;
    final made = await widget.repository.convertToSalesOrder(id);
    String? number;
    try {
      number = await widget.repository.salesOrderNumberOf(made);
    } catch (_) {
      number = null;
    }
    if (!mounted) return;
    _applySaved(
        cur.copyWith(
            status: QuotationStatus.convertedToOrder,
            convertedToSalesOrderId: made,
            convertedToSalesOrderNumber: number),
        tr('تم تحويل العرض إلى طلب بيع.'));
    widget.onSalesOrderCreated?.call(made);
  }

  /// يحفظ أولاً إن لزم (التحويلُ على مستندٍ محفوظ) ثم يحوّل إلى طلب.
  Future<void> _toOrder() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      var cur = _d;
      if (cur.id == null || docIsDirty) {
        cur = await widget.repository.saveDraft(cur);
      }
      await _toOrderSaved(cur);
    });
  }

  /// «اعتماد وتحويل»: لمن يملك الصلاحيتين.
  Future<void> _approveAndConvert() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      final saved = await widget.repository.saveAndApprove(_d);
      if (!mounted) return;
      setState(() => _d = saved);
      await _toOrderSaved(saved);
    });
  }

  /// P3-ج2: «تحويل جزئي إلى طلب بيع» — كمياتٌ مختارة (≤ المتبقّي)؛ يبقى العرضُ
  /// معتمداً (محوَّلاً جزئياً) حتى تُغطّى كلُّ الأسطر فيصير «محوَّلاً».
  Future<void> _toOrderPartial() async {
    final id = _d.id;
    if (id == null || !_d.canConvertPartiallyToOrder(_now)) return;
    final picked = await showPicPosPartialConvertDialog(context,
        title: tr('تحويل جزئي إلى طلب بيع'), lines: _d.lines);
    if (picked == null || !mounted) return;
    await _run(() async {
      final made = await widget.repository.convertToSalesOrderPartially(id, picked);
      if (!mounted) return;
      final lines = [
        for (final l in _d.lines)
          picked.containsKey(l.lineId)
              ? l.copyWith(convertedQty: l.convertedQty + picked[l.lineId]!)
              : l,
      ];
      final covered = lines.every((l) => l.remainingQty <= 0);
      _applySaved(
          _d.copyWith(
              lines: lines,
              status: covered ? QuotationStatus.converted : _d.status),
          covered
              ? tr('تم تحويل كامل العرض إلى طلبات بيع.')
              : tr('تم إنشاء طلب بيع بالكميات المحددة؛ العرض محوَّل جزئياً.'));
      widget.onSalesOrderCreated?.call(made);
    });
  }

  /// المتابعةُ التجاريّة: تُكتب بمسارٍ منفصل فورَ الاختيار (مستندٌ محفوظ).
  Future<void> _setFollowup(String? v) async {
    final id = _d.id;
    if (id == null) return;
    await _run(() async {
      await widget.repository.setFollowup(id, v);
      if (!mounted) return;
      setState(() => _d = _d.copyWith(followupStatus: v));
    });
  }

  Future<void> _toInvoice() async {
    if (!_gate(approve: true)) return;
    await _run(() async {
      var cur = _d;
      if (cur.id == null || docIsDirty) {
        cur = await widget.repository.saveDraft(cur);
      }
      final id = cur.id;
      if (id == null) return;
      final made = await widget.repository.convertToInvoice(id);
      String? number;
      try {
        number = await widget.repository.invoiceNumberOf(made);
      } catch (_) {
        number = null;
      }
      if (!mounted) return;
      _applySaved(
          cur.copyWith(
              status: QuotationStatus.converted,
              convertedToInvoiceId: made,
              convertedToInvoiceNumber: number),
          tr('تم تحويل العرض إلى فاتورة.'));
      widget.onInvoiceCreated?.call(made);
    });
  }

  Future<void> _copy() async {
    await _run(() async {
      final copy = await widget.repository.copyQuotation(_d);
      if (!mounted) return;
      _notes.text = copy.notes;
      _ref.text = copy.customerRef;
      _applySaved(copy, tr('تم نسخ العرض برقم جديد.'));
    });
  }

  Future<void> _cancel() async {
    final reason =
        await showPicPosCancelDialog(context, title: tr('إلغاء عرض السعر'));
    if (reason == null || !mounted) return;
    await _run(() async {
      final saved = await widget.repository.cancel(_d, reason);
      if (!mounted) return;
      _applySaved(
          saved.copyWith(
              status: QuotationStatus.cancelled,
              cancelReason: saved.cancelReason ?? reason),
          tr('تم إلغاء العرض.'));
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
    if (_d.status == QuotationStatus.draft && _editable && widget.canApprove) {
      _saveAndApprove();
    } else if (_d.canConvertToSalesOrder(_now) && widget.canConvert) {
      _toOrder();
    }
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
      moneyDigits: _digits,
    );
  }

  String _currencyCode() =>
      widget.lookups.currencyOf(_d.currencyId)?.code ?? 'JOD';

  String _statusText() {
    if (_d.isPartiallyConverted) return tr('محوَّل جزئياً');
    if (_d.status == QuotationStatus.approved) return tr('معتمد');
    if (_d.status == QuotationStatus.convertedToOrder) {
      return tr('محوَّل إلى طلب');
    }
    if (_d.status == QuotationStatus.converted) return tr('محوَّل إلى فاتورة');
    if (_d.status == QuotationStatus.cancelled) return tr('ملغى');
    return tr('مسودة');
  }

  @override
  Widget build(BuildContext context) {
    final d = _density;
    final approveIssues = _editable && widget.canApprove
        ? _d.issuesFor(approve: true)
        : const <SalesDocumentIssue>[];
    final shown =
        _editable ? _d.issuesFor(approve: widget.canApprove) : const <SalesDocumentIssue>[];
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
                      ..._linked(d),
                      SizedBox(height: d.gap + 2),
                      _headerCard(d, shown),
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
                      if (_d.id != null && _d.lines.any((l) => l.lineId != null)) ...[
                        SizedBox(height: d.gap + 2),
                        PicPosDocConversionCard(
                            lines: _d.lines,
                            density: d,
                            convertedLabel: tr('المحوَّل إلى طلب')),
                      ],
                      if (_d.id != null && !_d.isCancelled) ...[
                        SizedBox(height: d.gap + 2),
                        PicPosQuotationFollowup(
                          value: _d.followupStatus,
                          density: d,
                          enabled: !_busy,
                          onChanged: _setFollowup,
                        ),
                      ],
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
              title: tr('ملخص العرض'),
              totals: _d.totals,
              density: d,
              currencyCode: _currencyCode(),
              taxLabel: _taxLabel(),
              moneyDigits: _digits,
              actions: _actions(d, approveIssues.isEmpty),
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

  /// أزرارُ الحالة: بلا صلاحيةٍ ⇒ الزرُّ غيرُ موجود، وزرٌّ رئيسيٌّ واحد.
  List<Widget> _actions(PicPosInvoiceDensity d, bool approveReady) {
    final now = _now;
    final isDraft = _d.status == QuotationStatus.draft && _d.isEditable;
    final isApproved = _d.status == QuotationStatus.approved && _d.isEditable;
    final canSave = (isDraft || isApproved) && widget.canEdit;
    final canApprove = isDraft && widget.canEdit && widget.canApprove;
    final canApproveConvert = canApprove && widget.canConvert;
    final canToOrder = _d.canConvertToSalesOrder(now) && widget.canConvert;
    final canToInvoice = _d.canConvertToInvoice(now) && widget.canConvert;
    final canCancel = _d.id != null && widget.canCancel && (isDraft || isApproved);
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
      PicPosDocButton(
        key: const Key('q_copy'),
        density: d,
        label: tr('نسخ العرض'),
        icon: Icons.copy_all_outlined,
        onPressed: _busy || _d.lines.isEmpty ? null : _copy,
      ),
      if (canCancel)
        PicPosDocButton(
          key: const Key('q_cancel'),
          density: d,
          label: tr('إلغاء العرض'),
          icon: Icons.block,
          onPressed: _busy ? null : _cancel,
        ),
      if (canSave)
        PicPosDocButton(
          key: const Key('q_save_draft'),
          density: d,
          primary: !canApprove && !canToOrder,
          label: isDraft ? tr('حفظ كمسودة') : tr('حفظ التعديلات'),
          onPressed: _busy ? null : _saveDraft,
        ),
      if (canToInvoice)
        PicPosDocButton(
          key: const Key('q_to_invoice'),
          density: d,
          label: tr('تحويل إلى فاتورة'),
          icon: Icons.receipt_long_outlined,
          onPressed: _busy ? null : _toInvoice,
        ),
      if (canApproveConvert)
        PicPosDocButton(
          key: const Key('q_approve_convert'),
          density: d,
          label: tr('اعتماد وتحويل'),
          icon: Icons.shopping_cart_outlined,
          onPressed: _busy || !approveReady ? null : _approveAndConvert,
        ),
      if (canApprove)
        PicPosDocButton(
          key: const Key('q_save_approve'),
          density: d,
          primary: true,
          label: tr('حفظ واعتماد'),
          icon: Icons.check,
          onPressed: _busy || !approveReady ? null : _saveAndApprove,
        ),
      if (_d.canConvertPartiallyToOrder(now) && widget.canConvert)
        PicPosDocButton(
          key: const Key('q_to_order_partial'),
          density: d,
          label: tr('تحويل جزئي'),
          icon: Icons.call_split,
          onPressed: _busy ? null : _toOrderPartial,
        ),
      if (canToOrder)
        PicPosDocButton(
          key: const Key('q_to_order'),
          density: d,
          primary: true,
          label: tr('تحويل إلى طلب بيع'),
          icon: Icons.shopping_cart_outlined,
          onPressed: _busy ? null : _toOrder,
        ),
    ];
  }
}