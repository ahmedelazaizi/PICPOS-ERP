// واجهةُ مسودّة سند (إذن) التسليم للمندوبين — PicPos (S6A.1، ص7 من الـPDF).
//
// ═══ ما تفعله ═══
// مسودّةٌ مرتبطةٌ بفاتورة مبيعات: رقمُ الفاتورة إلزاميٌّ بحثاً نصيّاً، فيُجلَب
// العميلُ والأصنافُ والمطلوبُ والمسلَّمُ سابقاً (عدّةُ أذونٍ للفاتورة الواحدة)،
// ويُدخَل «المسلَّم الآن» بحقلٍ مُتحقَّقٍ منه (≤ المتبقي).
//
// ═══ ما لا تفعله — بقرار المالك ═══
// 🔴 **لا أثرَ مخزنيّاً ولا ماليّاً أبداً**: السندُ مستندُ شحنٍ؛ بعد الحفظ
//    والاعتماد لا يتغيّر مخزونٌ ولا حركةٌ ولا قيد. لذلك تعمل الشاشةُ على
//    [DeliveryNotePort] وحدَه (ستُّ طرائق، لا واحدةَ منها للمخزون).
// • **غيرُ مربوطةٍ بالتنقّل ولا بمسار حفظٍ فعليّ** — الربطُ في S6C.
// • سطحُ المكتب فقط، تحت «إدارة المندوبين» (لا تطبيقَ مندوبٍ بالهاتف).
// • **ولا استيرادَ لـ`data/database`**: حارسُ `presentation_db_import_guard`.
//
// الكثافةُ والتقاطُ الماسح وحارسُ الشاشة المتّسخة هي نفسُها المعتمدةُ للفاتورة
// (`invoice_form_picpos`) لا نسخةٌ منها.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/navigation/dirty_screens_registry.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/number_utils.dart';
import '../../domain/models/delivery_note_draft.dart';
import '../../domain/models/picpos_invoice_draft.dart' show PicPosNamedOption;
import '../../domain/repositories/delivery_note_port.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../invoice_form_picpos/picpos_invoice_scan_capture.dart';
import 'delivery_note_format.dart';
import 'delivery_note_invoice_search.dart';

part 'delivery_note_bar.dart';
part 'delivery_note_header.dart';
part 'delivery_note_lines.dart';

class DeliveryNoteForm extends StatefulWidget {
  const DeliveryNoteForm({
    super.key,
    required this.port,
    required this.onCancel,
    this.reps = const [],
    this.initialInvoice,
    this.onSaved,
    this.onViewInvoice,
    this.canApprove = true,
    this.touchMode = false,
    this.dirtyRegistry,
  });

  /// واجهةُ المستودع المجرّدة — لا اعتمادَ على قاعدةٍ ولا مخزن.
  final DeliveryNotePort port;
  final VoidCallback onCancel;

  /// المندوبون (موظفون بصفة مندوب) — الاختيارُ للعرض والحفظ فقط.
  final List<PicPosNamedOption> reps;

  /// فاتورةٌ تُفتح عليها الشاشةُ مسبقاً (مثلاً من قائمة الفواتير).
  final DeliveryInvoiceInfo? initialInvoice;

  /// بعد نجاح الحفظ أو الاعتماد (يقرّر المستدعي: إغلاقٌ أو إبقاء).
  final ValueChanged<DeliveryNoteSaveResult>? onSaved;

  /// «عرض الفاتورة» — `null` ⇒ لا زرّ.
  final ValueChanged<int>? onViewInvoice;

  /// صلاحيةُ `delivery_notes_approve` — دونها يبقى الحفظُ مسودّةً فقط.
  final bool canApprove;
  final bool touchMode;
  final DirtyScreensRegistry? dirtyRegistry;

  @override
  State<DeliveryNoteForm> createState() => _DeliveryNoteFormState();
}

class _DeliveryNoteFormState extends State<DeliveryNoteForm> {
  DeliveryNoteDraft _draft = DeliveryNoteDraft(deliveryDate: DateTime.now());
  final _delivered = <int, TextEditingController>{};
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  final _invoiceFocus = FocusNode();
  final _tableScroll = ScrollController();

  String _numberPreview = '';
  bool _loadingInvoice = false;
  bool _saving = false;
  bool _saved = false;
  bool _discarded = false;

  PicPosInvoiceDensity get _density =>
      PicPosInvoiceDensity.of(touchMode: widget.touchMode);

  late final PicPosScanCapture _scan = PicPosScanCapture(
    isActive: () => mounted && (ModalRoute.of(context)?.isCurrent ?? true),
    ownsFocus: () => _invoiceFocus.hasFocus,
    onBarcode: _scanBarcode,
  );

  @override
  void initState() {
    super.initState();
    if (widget.initialInvoice != null) _applyInvoice(widget.initialInvoice!);
    _loadNumberPreview();
    _scan.attach();
    widget.dirtyRegistry?.register(
      this,
      screenIndex: null,
      isDirty: _hasUnsavedData,
      confirmDiscard: _confirmDiscard,
    );
  }

  @override
  void dispose() {
    _scan.detach();
    widget.dirtyRegistry?.unregister(this);
    for (final c in _delivered.values) {
      c.dispose();
    }
    _addressController.dispose();
    _notesController.dispose();
    _invoiceFocus.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  Future<void> _loadNumberPreview() async {
    try {
      final n = await widget.port.peekNoteNumber();
      if (mounted) setState(() => _numberPreview = n);
    } catch (_) {
      // العرضُ وحدَه: الخادمُ هو الذي يخصّص الرقمَ عند الحفظ.
    }
  }

  // ── الفاتورة ────────────────────────────────────────────────────────────
  void _applyInvoice(DeliveryInvoiceInfo info) {
    for (final c in _delivered.values) {
      c.dispose();
    }
    _delivered.clear();
    final next = DeliveryNoteDraft.forInvoice(
      info,
      deliveryDate: _draft.deliveryDate,
      prepStatus: _draft.prepStatus,
    ).copyWith(deliveryAddress: _draft.deliveryAddress, notes: _draft.notes);
    for (final l in next.lines) {
      _delivered[l.invoiceItemId] = TextEditingController(text: '0');
    }
    _draft = next;
  }

  Future<void> _pickInvoice(DeliveryInvoiceSummary s) async {
    setState(() => _loadingInvoice = true);
    try {
      final info = await widget.port.loadInvoice(s.invoiceId);
      if (!mounted) return;
      if (info == null) {
        _toast(tr('تعذّر العثور على الفاتورة'));
        return;
      }
      setState(() => _applyInvoice(info));
    } finally {
      if (mounted) setState(() => _loadingInvoice = false);
    }
  }

  Future<void> _clearInvoice() async {
    final anyDelivered = _draft.lines.any((l) => l.deliveredNow != 0);
    if (anyDelivered && !await _confirmDiscard()) return;
    _discarded = false;
    if (!mounted) return;
    setState(() {
      for (final c in _delivered.values) {
        c.dispose();
      }
      _delivered.clear();
      _draft = _draft.copyWith(clearInvoice: true, lines: const []);
    });
  }

  // ── الكمّيّات ───────────────────────────────────────────────────────────
  void _onDeliveredChanged(int index, String text) {
    final t = text.trim();
    final v = t.isEmpty ? 0.0 : (NumberUtils.tryParseLocale(t) ?? double.nan);
    final lines = [..._draft.lines];
    lines[index] = lines[index].copyWith(deliveredNow: v);
    setState(() => _draft = _draft.copyWith(lines: lines));
  }

  void _setDelivered(int index, double v) {
    final l = _draft.lines[index];
    _delivered[l.invoiceItemId]?.text = fmtDeliveryQty(v);
    final lines = [..._draft.lines];
    lines[index] = l.copyWith(deliveredNow: v);
    setState(() => _draft = _draft.copyWith(lines: lines));
  }

  /// مبدّلُ «تسليم كل المتبقي».
  void _toggleDeliverAll(bool on) {
    for (var i = 0; i < _draft.lines.length; i++) {
      _setDelivered(i, on ? _draft.lines[i].remaining : 0);
    }
  }

  bool _scanBarcode(String code) {
    final i = _draft.lines.indexWhere(
      (l) => l.barcode.isNotEmpty && l.barcode == code,
    );
    if (i < 0) return false;
    final l = _draft.lines[i];
    final cur = l.deliveredNow.isNaN ? 0.0 : l.deliveredNow;
    if (cur + 1 > l.remaining + kDeliveryQtyEpsilon) {
      _toast(tr('لا متبقّي كافٍ لهذا الصنف'));
    } else {
      _setDelivered(i, normalizeDeliveryQty(cur + 1));
    }
    return true;
  }

  // ── الحارس والحفظ ───────────────────────────────────────────────────────
  bool _hasUnsavedData() =>
      !_saved &&
      !_saving &&
      !_discarded &&
      (_draft.invoice != null ||
          _addressController.text.trim().isNotEmpty ||
          _notesController.text.trim().isNotEmpty);

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تجاهل إذن التسليم؟')),
        content: Text(
          tr('في الإذن بياناتٌ لم تُحفَظ — إن غادرتَه الآن ستضيع.'),
        ),
        actions: [
          TextButton(
            key: const Key('delivery_note_discard_stay'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('متابعة التحرير')),
          ),
          FilledButton(
            key: const Key('delivery_note_discard_confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('تجاهل ومغادرة')),
          ),
        ],
      ),
    );
    if (discard == true) _discarded = true;
    return discard == true;
  }

  Future<void> _requestCancel() async {
    if (_saving) return;
    if (_hasUnsavedData() && !await _confirmDiscard()) return;
    if (mounted) widget.onCancel();
  }

  Future<void> _submit({required bool approve}) async {
    if (_saving) return;
    final issues = approve ? _draft.approveIssues() : _draft.saveIssues();
    if (issues.isNotEmpty) {
      _toast(deliveryIssueText(issues.first));
      return;
    }
    if (approve && !widget.canApprove) return;
    setState(() => _saving = true);
    try {
      final result = approve
          ? await widget.port.saveAndApprove(_draft)
          : await widget.port.saveDraft(_draft);
      _saved = true;
      widget.onSaved?.call(result);
    } on DeliveryNoteRejected catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast(tr('تعذّر حفظ إذن التسليم'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _preview() async {
    if (_saving) return;
    if (_draft.invoice == null) {
      _toast(deliveryIssueText(DeliveryDraftIssue.noInvoice));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.port.previewPrint(_draft);
    } catch (_) {
      _toast(tr('تعذّرت المعاينة'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final d = _density;
    final issues = _draft.saveIssues();
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? ui.TextDirection.rtl,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f2):
              _invoiceFocus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.f9): () {
            if (!_saving && widget.canApprove) _submit(approve: true);
          },
          const SingleActivator(LogicalKeyboardKey.escape): _requestCancel,
        },
        child: Focus(
          autofocus: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  key: const Key('delivery_note_body_scroll'),
                  padding: EdgeInsets.all(d.cellPad + 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _DeliveryTitle(density: d),
                      SizedBox(height: d.gap + 2),
                      _DeliveryHeader(state: this, scale: scale),
                      if (_draft.invoice != null) ...[
                        SizedBox(height: d.gap + 2),
                        _DeliveryInvoiceStrip(state: this),
                      ],
                      SizedBox(height: d.gap + 2),
                      _DeliveryLinesCard(state: this, scale: scale),
                      if (_draft.overDeliveredLines.isNotEmpty) ...[
                        SizedBox(height: d.gap),
                        _banner(
                          key: const Key('delivery_note_over_alert'),
                          color: AppColors.error,
                          icon: PhosphorIconsBold.warning,
                          text: tr(
                            'تنبيه: مرتجعٌ بعد التسليم في {p0} أسطر — المسلَّم أكبر من المطلوب الآن.',
                            {'p0': '${_draft.overDeliveredLines.length}'},
                          ),
                        ),
                      ],
                      if (_draft.invoice != null && issues.isNotEmpty) ...[
                        SizedBox(height: d.gap),
                        for (final i in issues)
                          if (i != DeliveryDraftIssue.invalidQuantity)
                            _banner(
                              key: Key('delivery_note_issue_${i.name}'),
                              color: AppColors.error,
                              icon: PhosphorIconsBold.prohibit,
                              text: deliveryIssueText(i),
                            ),
                      ],
                    ],
                  ),
                ),
              ),
              _DeliveryBottomBar(state: this),
            ],
          ),
        ),
      ),
    );
  }

  Widget _banner({
    required Key key,
    required Color color,
    required IconData icon,
    required String text,
  }) {
    final d = _density;
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        border: Border.all(color: color.withValues(alpha: .5)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: d.fieldText,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeliveryTitle extends StatelessWidget {
  const _DeliveryTitle({required this.density});
  final PicPosInvoiceDensity density;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(PhosphorIconsBold.truck, size: 22, color: AppColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr('إذن تسليم جديد'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}
