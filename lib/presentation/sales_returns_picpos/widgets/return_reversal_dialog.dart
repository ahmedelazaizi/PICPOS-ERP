// حوار «عكس مرتجع مرحَّل» (الدفعة 5 من تصميم عكس المرتجع §2.2–2.4).
//
// يعرض سندَ المرتجع `SRET-N` وفاتورتَه الأصل ومبلغَه، ويطلب السببَ (≥ 5 أحرف)
// والطرفَ النقدي — (د) تسويةٌ مقابل فائض وردية مغلقة، أو (ج) خسائرُ أخطاء
// تشغيل — ودليلاً اختيارياً. وعند التنفيذ: تأكيدٌ نهائيٌّ بالأثر، ثم موافقةُ
// مسؤولٍ آخرَ يملك `approve_journal`، ثم `SalesReturnReversalService.reverse`.
// رفضُ الخدمة يُعرض بنصّها العربيّ داخل الحوار، فلا يُعرض خطأٌ خام.
//
// ⚠️ المفتاحُ الممرَّر للخدمة هو سندُ المرتجع `SRET-N` لا معرّفُ الفاتورة وحده.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../data/providers/providers.dart' show authProvider;
import '../../../data/providers/return_reversal_providers.dart';
import '../../../domain/models/return_reversal_request.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../shared_widgets/return_records_view.dart' show returnRecordMoney;
import 'return_reversal_approver.dart';
import 'return_reversal_shift_picker.dart';

/// ما يُعكس: السندُ بعينه على فاتورته الأصل.
class ReturnReversalSubject {
  const ReturnReversalSubject({
    required this.originalInvoiceId,
    required this.originalInvoiceNumber,
    required this.voucher,
    required this.amount,
  });
  final int originalInvoiceId;
  final String originalInvoiceNumber;
  final String voucher;
  final double amount;
}

/// يفتح الحوار؛ يعيد نتيجةَ العكس عند النجاح و`null` عند الإلغاء.
Future<ReturnReversalResult?> showReturnReversalDialog(
  BuildContext context,
  ReturnReversalSubject subject,
) => showDialog<ReturnReversalResult>(
  context: context,
  barrierDismissible: false,
  builder: (_) => ReturnReversalDialog(subject: subject),
);

class ReturnReversalDialog extends ConsumerStatefulWidget {
  const ReturnReversalDialog({super.key, required this.subject});
  final ReturnReversalSubject subject;

  @override
  ConsumerState<ReturnReversalDialog> createState() =>
      _ReturnReversalDialogState();
}

class _ReturnReversalDialogState extends ConsumerState<ReturnReversalDialog> {
  final _reason = TextEditingController();
  final _evidence = TextEditingController();
  ReturnReversalCashSide? _side;
  int? _shiftId;
  bool _busy = false;
  String? _error;

  ReturnReversalSubject get _s => widget.subject;

  @override
  void dispose() {
    _reason.dispose();
    _evidence.dispose();
    super.dispose();
  }

  bool get _reasonOk =>
      _reason.text.trim().length >= ReturnReversalRequest.minReasonLength;

  bool get _canRun =>
      !_busy &&
      _reasonOk &&
      _side != null &&
      (_side != ReturnReversalCashSide.shiftSurplus || _shiftId != null);

  String get _sideLabel => _side == ReturnReversalCashSide.shiftSurplus
      ? tr('تسوية مقابل فائض الوردية')
      : tr('خسائر أخطاء تشغيل');

  Future<void> _run() async {
    final executor = ref.read(authProvider).user?.id;
    if (executor == null) {
      setState(() => _error = tr('لم يُحدَّد المستخدم المنفِّذ'));
      return;
    }
    final confirmed = await showPicPosConfirm(
      context,
      icon: PhosphorIconsBold.arrowCounterClockwise,
      title: tr('تأكيد عكس المرتجع'),
      message: tr(
        'سيُنشأ قيد عكسي مطابق للقيد الأصلي للمرتجع {p0} مع قيد الطرف النقدي ({p1})، وتُعاد حركة المخزون بالتكلفة التاريخية. لا يُحذف أي قيد ولا يُعدَّل.',
        {'p0': _s.voucher, 'p1': _sideLabel},
      ),
      confirmLabel: tr('تنفيذ العكس'),
      accent: AppColors.warning,
    );
    if (!confirmed || !mounted) return;
    final approver = await ref.read(returnReversalApproverProvider)(context);
    if (!mounted) return;
    if (approver == null) {
      setState(() => _error = tr('لم تتم موافقة المسؤول على العكس'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final evidence = _evidence.text.trim();
      final result = await ref
          .read(salesReturnReversalServiceProvider)
          .reverse(
            ReturnReversalRequest(
              originalInvoiceId: _s.originalInvoiceId,
              returnVoucher: _s.voucher,
              cashSide: _side!,
              reason: _reason.text.trim(),
              executedBy: executor,
              approvedBy: approver,
              shiftId: _side == ReturnReversalCashSide.shiftSurplus
                  ? _shiftId
                  : null,
              evidence: evidence.isEmpty ? null : evidence,
            ),
          );
      if (mounted) Navigator.pop(context, result);
    } on ReturnReversalException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (e, stack) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppErrorHandler.handle(context, e, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reasonTouched = _reason.text.isNotEmpty;
    // مبلغُ صرف هذا السند بعينه (سجلُّ الصفّ قد يجمع مرتجعاتِ الفاتورة كلَّها).
    final amount = ref
            .watch(returnReversalShiftsProvider((
              invoiceId: _s.originalInvoiceId,
              voucher: _s.voucher,
            )))
            .asData
            ?.value
            .amount ??
        _s.amount;
    return PicPosDialog(
      icon: PhosphorIconsBold.arrowCounterClockwise,
      accent: AppColors.warning,
      width: 620,
      title: tr('عكس مرتجع مرحَّل'),
      subtitle: tr('يُنشأ قيد عكسي ولا يُحذف أي قيد'),
      onCancel: _busy ? null : () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: tr('تنفيذ العكس'),
        icon: PhosphorIconsBold.check,
        busy: _busy,
        onPressed: _canRun ? _run : null,
      ),
      body: [
        PicPosDialogSummary(
          rows: [
            (label: tr('سند المرتجع'), value: _s.voucher, color: null),
            (
              label: tr('الفاتورة الأصلية'),
              value: _s.originalInvoiceNumber,
              color: null,
            ),
            (
              label: tr('المبلغ'),
              value: returnRecordMoney(amount),
              color: AppColors.error,
            ),
          ],
        ),
        const SizedBox(height: 12),
        PicPosDialogField(
          label: tr('سبب العكس'),
          required: true,
          boxed: false,
          child: TextField(
            key: const Key('return_reversal_reason'),
            controller: _reason,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              errorText: reasonTouched && !_reasonOk
                  ? tr('سبب العكس إلزامي ({p0} أحرف على الأقل)', {
                      'p0': ReturnReversalRequest.minReasonLength,
                    })
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 12),
        PicPosDialogField(
          label: tr('الطرف النقدي'),
          required: true,
          boxed: false,
          child: SegmentedButton<ReturnReversalCashSide>(
            key: const Key('return_reversal_side'),
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: ReturnReversalCashSide.shiftSurplus,
                label: Text(tr('تسوية مقابل فائض الوردية')),
              ),
              ButtonSegment(
                value: ReturnReversalCashSide.operatingLoss,
                label: Text(tr('خسائر أخطاء تشغيل')),
              ),
            ],
            selected: {?_side},
            onSelectionChanged: _busy
                ? null
                : (s) => setState(() {
                    _side = s.isEmpty ? null : s.first;
                    _shiftId = null;
                  }),
          ),
        ),
        if (_side == ReturnReversalCashSide.operatingLoss)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('يُرحَّل مؤقتاً على حساب العجز النقدي'),
              style: const TextStyle(fontSize: FontScale.caption),
            ),
          ),
        if (_side == ReturnReversalCashSide.shiftSurplus)
          ReturnReversalShiftPicker(
            keyOf: (invoiceId: _s.originalInvoiceId, voucher: _s.voucher),
            value: _shiftId,
            onChanged: _busy ? null : (v) => setState(() => _shiftId = v),
          ),
        const SizedBox(height: 12),
        PicPosDialogField(
          label: tr('دليل (اختياري)'),
          boxed: false,
          child: TextField(
            key: const Key('return_reversal_evidence'),
            controller: _evidence,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ),
        const SizedBox(height: 12),
        PicPosDialogBanner(
          icon: PhosphorIconsBold.usersThree,
          color: AppColors.warning,
          text: tr(
            'يلزم مسؤول آخر غير المنفِّذ يملك اعتماد القيود لإدخال كلمة مروره عند التنفيذ',
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          PicPosDialogBanner(
            key: const Key('return_reversal_error'),
            icon: PhosphorIconsBold.warning,
            color: AppColors.error,
            text: _error!,
          ),
        ],
      ],
    );
  }
}
