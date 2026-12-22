// واجهةُ إذن (سند) التسليم للمندوبين — PicPos (ص7 من الـPDF)، على دورة حياة
// schema_201_spec_v2 §2.
//
// ═══ ما تفعله ═══
// إذنٌ مرتبطٌ بفاتورة مبيعات: رقمُ الفاتورة إلزاميٌّ بحثاً نصيّاً، فيُجلَب
// العميلُ والأصنافُ والمطلوبُ والمحسوبُ على الأذون (مسلَّمةً ومفتوحةً) وتقدّمُ
// التسليم، وتُدخَل «كمية الإذن» بحقلٍ مُتحقَّقٍ منه (≤ المتبقي) عند **الإصدار**
// فقط. حالتان: «لم يتم التسليم» ثم «تم التسليم» (تأكيد). والإذنُ غيرُ المسلَّم
// يُلغى **بسببٍ إلزاميّ** (علامةٌ لا حالةٌ ثالثة). **لا تعديلَ بعد الإصدار**: كلُّ
// حقلٍ وكميةٍ مقفلةٌ حينئذٍ.
//
// ═══ ما لا تفعله — بقرار المالك ═══
// 🔴 **لا أثرَ مخزنيّاً ولا ماليّاً أبداً**: السندُ مستندُ شحنٍ؛ بعد الإصدار
//    والتأكيد والإلغاء لا يتغيّر مخزونٌ ولا حركةٌ ولا قيد. لذلك تعمل الشاشةُ على
//    [DeliveryNotePort] وحدَه (طرائقُ الإذن فقط، لا واحدةَ منها للمخزون).
// • سطحُ المكتب فقط، تحت «إدارة المندوبين» (لا تطبيقَ مندوبٍ بالهاتف).
// • **ولا استيرادَ لـ`data/database`**: حارسُ `presentation_db_import_guard`.
// • **لا رقمَ متوقَّعاً**: «يُولَّد عند الإصدار» ويظهر الحقيقيُّ بعده.
// • **زرٌّ رئيسيٌّ واحد** («إصدار الإذن») في الشريط السفليّ بلا تكرارٍ علويّ.
//
// الكثافةُ والتقاطُ الماسح وحارسُ الشاشة المتّسخة هي نفسُها المعتمدةُ للفاتورة
// (`invoice_form_picpos`) لا نسخةٌ منها.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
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
part 'delivery_note_extras.dart';
part 'delivery_note_header.dart';
part 'delivery_note_lines.dart';

class DeliveryNoteForm extends StatefulWidget {
  const DeliveryNoteForm({
    super.key,
    required this.port,
    required this.onCancel,
    this.reps = const [],
    this.initialInvoice,
    this.initialNote,
    this.onSaved,
    this.onViewInvoice,
    this.onOpenNote,
    this.canIssue = true,
    this.canConfirm = true,
    this.canCancel = true,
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

  /// إذنٌ محفوظٌ (من [DeliveryNotePort.loadNote]) يُفتح للعرض: **لا تعديلَ بعد
  /// الإصدار** فيُعرض للقراءة فقط بشارة حالته، مع تأكيدٍ/إلغاءٍ لغير المسلَّم.
  final DeliveryNoteDraft? initialNote;

  /// بعد نجاح الإصدار أو التأكيد أو الإلغاء (يقرّر المستدعي: إغلاقٌ أو إبقاء).
  final ValueChanged<DeliveryNoteSaveResult>? onSaved;

  /// «عرض الفاتورة» — `null` ⇒ لا زرّ.
  final ValueChanged<int>? onViewInvoice;

  /// فتحُ إذنٍ سابقٍ من شريحته — `null` ⇒ الشرائحُ للعرض فقط.
  final ValueChanged<int>? onOpenNote;

  /// صلاحياتُ `delivery_notes_issue` / `_confirm` / `_cancel` (بفرع الفاتورة).
  /// دونها يُعطَّل الزرُّ المقابل مع بيان السبب نصّاً.
  final bool canIssue;
  final bool canConfirm;
  final bool canCancel;
  final bool touchMode;
  final DirtyScreensRegistry? dirtyRegistry;

  @override
  State<DeliveryNoteForm> createState() => _DeliveryNoteFormState();
}

class _DeliveryNoteFormState extends State<DeliveryNoteForm> {
  DeliveryNoteDraft _draft = DeliveryNoteDraft(
    deliveryDate: DateTime.now(),
    clientRequestId: newDeliveryRequestId(),
  );
  final _delivered = <int, TextEditingController>{};
  final _focus = <int, FocusNode>{};
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  final _invoiceFocus = FocusNode();

  /// تمريرُ الجدول الأفقيّ (مع [Scrollbar] ظاهرٍ عند الضيق) وتمريرُ أسطره.
  final _tableScroll = ScrollController();
  final _rowsScroll = ScrollController();
  final _bodyScroll = ScrollController();

  /// لقياس ارتفاع الشريط السفليّ (يطفو الإشعارُ فوقه).
  final _barKey = GlobalKey();

  bool _loadingInvoice = false;
  bool _saving = false;
  bool _saved = false;
  bool _discarded = false;

  /// منعُ النقر المزدوج: يُرفع قبل أيّ `await` فلا يمرّ نداءان.
  bool _inFlight = false;

  /// رسالةُ آخر رفضِ تعارضٍ — تبقى ظاهرةً حتى يعدّل المستخدمُ شيئاً.
  String? _conflict;
  Timer? _scanFocusTimer;

  PicPosInvoiceDensity get _density =>
      PicPosInvoiceDensity.of(touchMode: widget.touchMode);

  /// **لا تعديلَ بعد الإصدار**: التحريرُ للإذن الجديد فقط.
  bool get _editable => _draft.isNew;

  late final PicPosScanCapture _scan = PicPosScanCapture(
    isActive: () => mounted && (ModalRoute.of(context)?.isCurrent ?? true),
    ownsFocus: () => _invoiceFocus.hasFocus,
    onBarcode: _scanBarcode,
  );

  @override
  void initState() {
    super.initState();
    if (widget.initialNote != null) {
      _applyNote(widget.initialNote!);
    } else if (widget.initialInvoice != null) {
      _applyInvoice(widget.initialInvoice!);
    }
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
    _scanFocusTimer?.cancel();
    _scan.detach();
    widget.dirtyRegistry?.unregister(this);
    _disposeRows();
    _addressController.dispose();
    _notesController.dispose();
    _invoiceFocus.dispose();
    _tableScroll.dispose();
    _rowsScroll.dispose();
    _bodyScroll.dispose();
    super.dispose();
  }

  void _disposeRows() {
    for (final c in _delivered.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    _delivered.clear();
    _focus.clear();
  }

  FocusNode _focusFor(int itemId) => _focus.putIfAbsent(itemId, FocusNode.new);

  // ── الفاتورة والإذن المحفوظ ─────────────────────────────────────────────
  /// يبني الأسطرَ من [info]. مع [keep] (إعادةُ تحميلٍ بعد تعارض) يُبقي ما أدخله
  /// المستخدمُ لكلّ سطرٍ قدرَ الإمكان: النصُّ في الحقل والقيمةُ في المسودّة،
  /// والزائدُ عن المتبقي الجديد يُعلَّم خطأً موضعيّاً.
  void _applyInvoice(DeliveryInvoiceInfo info, {Map<int, double>? keep}) {
    final old = Map<int, TextEditingController>.of(_delivered);
    final oldFocus = Map<int, FocusNode>.of(_focus);
    _delivered.clear();
    _focus.clear();
    var next = DeliveryNoteDraft.forInvoice(
      info,
      deliveryDate: _draft.deliveryDate,
      clientRequestId: _draft.clientRequestId,
    ).copyWith(deliveryAddress: _draft.deliveryAddress, notes: _draft.notes);
    if (keep != null) {
      next = next.copyWith(
        status: _draft.status,
        noteId: _draft.noteId,
        noteNumber: _draft.noteNumber,
        repEmployeeId: _draft.repEmployeeId,
      );
    }
    final lines = <DeliveryNoteLine>[];
    for (final l in next.lines) {
      final id = l.invoiceItemId;
      final reuse = keep != null && old.containsKey(id);
      if (reuse) {
        _delivered[id] = old.remove(id)!;
        final f = oldFocus.remove(id);
        if (f != null) _focus[id] = f;
        lines.add(l.copyWith(deliveredNow: keep[id] ?? 0));
      } else {
        _delivered[id] = TextEditingController(text: '0');
        lines.add(l);
      }
    }
    for (final c in old.values) {
      c.dispose();
    }
    for (final f in oldFocus.values) {
      f.dispose();
    }
    _draft = next.copyWith(lines: lines);
  }

  /// يفتح إذناً محفوظاً: الحقولُ من الإذن، وغيرُ المسودّة للقراءة فقط.
  void _applyNote(DeliveryNoteDraft note) {
    _disposeRows();
    _draft = note.clientRequestId.isEmpty
        ? note.copyWith(clientRequestId: newDeliveryRequestId())
        : note;
    for (final l in _draft.lines) {
      _delivered[l.invoiceItemId] = TextEditingController(
        text: fmtDeliveryQty(l.deliveredNow),
      );
    }
    _addressController.text = _draft.deliveryAddress;
    _notesController.text = _draft.notes;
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
    if (!_editable) return; // الإذنُ الصادرُ مرتبطٌ بفاتورته نهائيّاً.
    final anyDelivered = _draft.lines.any((l) => l.deliveredNow != 0);
    if (anyDelivered && !await _confirmDiscard()) return;
    _discarded = false;
    if (!mounted) return;
    setState(() {
      _disposeRows();
      _draft = _draft.copyWith(clearInvoice: true, lines: const []);
    });
  }

  // ── الكمّيّات ───────────────────────────────────────────────────────────
  void _onDeliveredChanged(int index, String text) {
    final t = text.trim();
    final v = t.isEmpty ? 0.0 : (NumberUtils.tryParseLocale(t) ?? double.nan);
    final lines = [..._draft.lines];
    lines[index] = lines[index].copyWith(deliveredNow: v);
    setState(() {
      _conflict = null;
      _draft = _draft.copyWith(lines: lines);
    });
  }

  void _setDelivered(int index, double v) {
    final l = _draft.lines[index];
    _delivered[l.invoiceItemId]?.text = fmtDeliveryQty(v);
    final lines = [..._draft.lines];
    lines[index] = l.copyWith(deliveredNow: v);
    setState(() {
      _conflict = null;
      _draft = _draft.copyWith(lines: lines);
    });
  }

  /// مبدّلُ «تسليم كل المتبقي».
  void _toggleDeliverAll(bool on) {
    for (var i = 0; i < _draft.lines.length; i++) {
      _setDelivered(i, on ? _draft.lines[i].remaining : 0);
    }
  }

  // ── التركيز بلوحة المفاتيح والماسح ──────────────────────────────────────
  /// يركّز حقلَ «المسلَّم الآن» للسطر [i] ويحدّد نصَّه كلَّه (الكتابةُ تستبدله)
  /// ويمرّر الجدولَ ليظهر.
  void _focusRow(int i) {
    if (i < 0 || i >= _draft.lines.length) return;
    final id = _draft.lines[i].invoiceItemId;
    final node = _focus[id];
    final c = _delivered[id];
    if (node == null || c == null) return;
    node.requestFocus();
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    final ctx = node.context;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: .5, duration: Duration.zero);
    }
  }

  /// Enter و↓ ⇒ السطرُ التالي، و↑ ⇒ السابق (يبقى في الطرف عند أوّلٍ/آخر سطر).
  KeyEventResult _onRowKey(int i, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final down =
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.arrowDown;
    final up = k == LogicalKeyboardKey.arrowUp;
    if (!down && !up) return KeyEventResult.ignored;
    if (e is KeyRepeatEvent && k != LogicalKeyboardKey.arrowDown && !up) {
      return KeyEventResult.handled;
    }
    _focusRow(down ? i + 1 : i - 1);
    return KeyEventResult.handled;
  }

  bool _scanBarcode(String code) {
    if (!_editable) return false;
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
    // يُؤخَّر التركيزُ لحظةً: الملتقِطُ ينزع حروفَ الباركود من الحقل الذي كان
    // مركَّزاً (ولو أعاد المحاولةَ بعد 60ms) قبل أن ينتقل التركيزُ إلى السطر.
    _scanFocusTimer?.cancel();
    _scanFocusTimer = Timer(const Duration(milliseconds: 90), () {
      if (mounted) _focusRow(i);
    });
    return true;
  }

  // ── الحارس والحفظ ───────────────────────────────────────────────────────
  bool _hasUnsavedData() =>
      !_saved &&
      !_saving &&
      !_discarded &&
      _editable &&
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

  /// أسبابُ منع الإصدار نصّاً (للزرّ المعطَّل وF9).
  List<String> get _issueReasons =>
      deliveryIssueReasons(_draft, permitted: widget.canIssue);

  /// **يُصدِر** الإذنَ الجديد. رفضٌ قاطعٌ ⇒ مفتاحُ طلبٍ جديد؛ وانقطاعٌ مجهولُ
  /// النتيجة ⇒ المفتاحُ نفسُه فلا يتكرّر الإذنُ عند الإعادة.
  Future<void> _issue() async {
    if (_inFlight || !_draft.isNew) return;
    final reasons = _issueReasons;
    if (reasons.isNotEmpty) {
      _toast(reasons.join('\n'));
      return;
    }
    _inFlight = true;
    setState(() {
      _saving = true;
      _conflict = null;
    });
    try {
      final result = await widget.port.issue(_draft);
      _saved = true;
      if (mounted) {
        setState(
          () => _draft = _draft.copyWith(
            status: DeliveryNoteStatus.notDelivered,
            noteId: result.noteId,
            noteNumber: result.noteNumber,
          ),
        );
        _toast(
          tr('تم إصدار إذن التسليم {p0}', {'p0': result.noteNumber}),
          ok: true,
        );
      }
      widget.onSaved?.call(result);
      await _refreshNote(result.noteId);
    } on DeliveryNoteConflict catch (e) {
      await _handleConflict(e.message);
    } on DeliveryNoteRejected catch (e) {
      // رفضٌ قاطعٌ: لم يُحفَظ شيءٌ، فالمحاولةُ التاليةُ طلبٌ جديد.
      _draft = _draft.copyWith(clientRequestId: newDeliveryRequestId());
      _toast(e.message);
    } catch (_) {
      // انقطاعٌ مجهولُ النتيجة: يبقى المفتاحُ نفسُه فلا يتكرّر الإذنُ عند الإعادة.
      _toast(tr('تعذّر إصدار إذن التسليم'));
    } finally {
      _inFlight = false;
      if (mounted) setState(() => _saving = false);
    }
  }

  /// يؤكّد تسليمَ إذنٍ صادر؛ يعيد الخادمُ فحصَ المتبقي (قد يقع مرتجعٌ بعد
  /// الإصدار) فيرفض بتعارضٍ ⇒ يُعاد تحميلُ الإذن وتظهر رسالةُ التعارض.
  Future<void> _confirm() async {
    final id = _draft.noteId;
    if (_inFlight || id == null || !_draft.canConfirm) return;
    _inFlight = true;
    setState(() {
      _saving = true;
      _conflict = null;
    });
    try {
      final result = await widget.port.confirm(id);
      if (mounted) {
        setState(
          () => _draft = _draft.copyWith(
            status: DeliveryNoteStatus.delivered,
            deliveredAt: DateTime.now(),
          ),
        );
        _toast(
          tr('تم تأكيد تسليم الإذن {p0}', {'p0': result.noteNumber}),
          ok: true,
        );
      }
      widget.onSaved?.call(result);
      await _refreshNote(id);
    } on DeliveryNoteConflict catch (e) {
      await _handleNoteConflict(id, e.message);
    } on DeliveryNoteRejected catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast(tr('تعذّر تأكيد التسليم'));
    } finally {
      _inFlight = false;
      if (mounted) setState(() => _saving = false);
    }
  }

  /// يلغي الإذنَ غيرَ المسلَّم بسببٍ **إلزاميّ** (حوارٌ لا يقبل فارغاً).
  Future<void> _cancelNote() async {
    final id = _draft.noteId;
    if (_inFlight || id == null || !_draft.canCancel) return;
    final reason = await _askCancelReason();
    if (reason == null || !mounted) return;
    _inFlight = true;
    setState(() {
      _saving = true;
      _conflict = null;
    });
    try {
      await widget.port.cancel(id, reason);
      if (mounted) {
        setState(
          () => _draft = _draft.copyWith(cancelled: true, cancelReason: reason),
        );
        _toast(tr('أُلغي إذن التسليم {p0}', {'p0': _draft.noteNumber ?? ''}),
            ok: true);
      }
      widget.onSaved?.call(
        DeliveryNoteSaveResult(noteId: id, noteNumber: _draft.noteNumber ?? ''),
      );
      await _refreshNote(id);
    } on DeliveryNoteConflict catch (e) {
      await _handleNoteConflict(id, e.message);
    } on DeliveryNoteRejected catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast(tr('تعذّر إلغاء الإذن'));
    } finally {
      _inFlight = false;
      if (mounted) setState(() => _saving = false);
    }
  }

  /// حوارُ سبب الإلغاء: الزرُّ معطَّلٌ ما دام السببُ فارغاً.
  Future<String?> _askCancelReason() => showDialog<String>(
    context: context,
    builder: (_) => const _DeliveryCancelReasonDialog(),
  );
  /// يعيد تحميلَ الإذن من المنفِّذ فتتحدّث شرائحُ الأذون وتقدّمُ التسليم؛ فشلُه لا
  /// يُظهَر (الحالةُ المحلّيةُ سبقته).
  Future<void> _refreshNote(int id) async {
    try {
      final fresh = await widget.port.loadNote(id);
      if (!mounted || fresh == null) return;
      setState(() => _applyNote(fresh));
    } catch (_) {
      // تبقى الحالةُ المحلّية.
    }
  }

  /// تعارضٌ على إذنٍ محفوظ: يُعاد تحميلُه (المتبقي الجديد) وتظهر الرسالة.
  Future<void> _handleNoteConflict(int id, String message) async {
    await _refreshNote(id);
    if (!mounted) return;
    setState(() => _conflict = message);
    if (_bodyScroll.hasClients) _bodyScroll.jumpTo(0);
    _toast(message);
  }

  /// رفضُ تعارض: يُعاد تحميلُ الفاتورة من المنفِّذ فيتحدّث المتبقي، ويبقى ما
  /// أدخله المستخدم، وتظهر رسالةُ التعارض (لا إصدارَ تلقائيّاً).
  Future<void> _handleConflict(String message) async {
    _draft = _draft.copyWith(clientRequestId: newDeliveryRequestId());
    final id = _draft.invoiceId;
    if (id != null) {
      try {
        final info = await widget.port.loadInvoice(id);
        if (!mounted) return;
        if (info != null) {
          final keep = {
            for (final l in _draft.lines) l.invoiceItemId: l.deliveredNow,
          };
          setState(() => _applyInvoice(info, keep: keep));
        }
      } catch (_) {
        // تعذّرت إعادةُ التحميل: تبقى الرسالةُ وتُعاد المحاولةُ يدويّاً.
      }
    }
    if (!mounted) return;
    setState(() => _conflict = message);
    if (_bodyScroll.hasClients) _bodyScroll.jumpTo(0);
    _toast(message);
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

  void _toast(String msg, {bool ok = false}) {
    if (!mounted) return;
    // يطفو الإشعارُ فوق الشريط السفليّ لا عليه، فلا يحجب زرَّ الاعتماد.
    final bar = _barKey.currentContext?.size?.height ?? 0;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: ok ? AppColors.success : AppColors.error,
        behavior: SnackBarBehavior.floating,
        margin: bar > 0 ? EdgeInsets.fromLTRB(16, 0, 16, bar + 8) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final d = _density;
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? ui.TextDirection.rtl,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f2):
              _invoiceFocus.requestFocus,
          // F9 يعرض أسبابَ التعطيل نصّاً إن كان الإصدارُ ممنوعاً.
          const SingleActivator(LogicalKeyboardKey.f9): () {
            if (!_saving && _draft.isNew) _issue();
          },
          const SingleActivator(LogicalKeyboardKey.escape): _requestCancel,
        },
        child: Focus(
          autofocus: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                // ترتيبُ التنقّل بالمفاتيح يتبع اتّجاه القراءة (يميناً ليساراً).
                child: FocusTraversalGroup(
                  key: const Key('delivery_note_focus_group'),
                  policy: ReadingOrderTraversalPolicy(),
                  child: SingleChildScrollView(
                    key: const Key('delivery_note_body_scroll'),
                    controller: _bodyScroll,
                    padding: EdgeInsets.all(d.cellPad + 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DeliveryTitle(density: d, draft: _draft),
                        // رسالةُ التعارض في أعلى الصفحة (يُرفع إليها التمريرُ)
                        // لا أسفلَ الجدول حيث قد تقع خارج الشاشة.
                        if (_conflict != null) ...[
                          SizedBox(height: d.gap),
                          _banner(
                            key: const Key('delivery_note_conflict_box'),
                            textKey: const Key('delivery_note_conflict_banner'),
                            color: AppColors.error,
                            icon: PhosphorIconsBold.arrowsClockwise,
                            text: _conflict!,
                          ),
                        ],
                        if (_draft.cancelled) ...[
                          SizedBox(height: d.gap),
                          _banner(
                            key: const Key('delivery_note_cancelled_box'),
                            textKey: const Key('delivery_note_cancelled_text'),
                            color: AppColors.error,
                            icon: PhosphorIconsBold.prohibit,
                            text: tr('أُلغي هذا الإذن — السبب: {p0}', {
                              'p0': _draft.cancelReason ?? '—',
                            }),
                          ),
                        ] else if (_draft.status ==
                            DeliveryNoteStatus.delivered) ...[
                          SizedBox(height: d.gap),
                          _banner(
                            key: const Key('delivery_note_delivered_box'),
                            textKey: const Key('delivery_note_delivered_text'),
                            color: AppColors.success,
                            icon: PhosphorIconsBold.checkCircle,
                            text: tr('تم تسليم هذا الإذن في {p0} — لا يُلغى ولا يُعدَّل', {
                              'p0': fmtDeliveryDate(_draft.deliveredAt),
                            }),
                          ),
                        ],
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
                              'تنبيه: مرتجعٌ بعد الإصدار في {p0} أسطر — المحسوب على الأذون أكبر من المطلوب الآن.',
                              {'p0': '${_draft.overDeliveredLines.length}'},
                            ),
                          ),
                        ],
                        SizedBox(height: d.gap + 2),
                        _DeliveryRulesCard(density: d),
                      ],
                    ),
                  ),
                ),
              ),
              KeyedSubtree(
                key: _barKey,
                child: _DeliveryBottomBar(state: this),
              ),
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
    Key? textKey,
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
          Icon(icon, size: IconScale.small, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              key: textKey,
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
