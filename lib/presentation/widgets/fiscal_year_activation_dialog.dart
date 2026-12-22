// FYA-C / d5: the dialog that takes the fiscal-year activation code from Avalon
// (design.md sections 3 and 6). It replaces the developer-password dialogs on
// the fiscal-year path: no password, no bypass flag.
//
// - The code field is multi-line and NOT obscured, so the user can compare
//   what was pasted with what was sent.
// - This device's machine id is shown with a copy button: it is what Avalon
//   needs to issue a code.
// - Every refusal shows its own Arabic message ([fyActivationMessage]) and the
//   dialog stays open; only an accepted code lets it close with `true`.
// - `createDirectly` (the start-up gate): after the code is accepted the user
//   confirms a name and an end date and the year is created here.
// - `activateExisting` (FYA-D / d7): the code activates the year the program
//   opened by itself and marked "waiting for activation"; nothing is created.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/fiscal_activation/fiscal_year_activation_gate.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_toast.dart';
import '../../data/providers/providers.dart';
import '../../services/fiscal_activation/fiscal_year_activation_service.dart';
import '../../services/license_service.dart';

/// "رمز تفعيل السنة من Avalon": opens a fiscal year only with a valid code.
class FiscalYearActivationDialog {
  FiscalYearActivationDialog._();

  /// Shows the dialog. Returns `true` only when the code was accepted (and, with
  /// [createDirectly], the year was created; with [activateExisting], the
  /// pending year was activated); `false` when the user cancelled.
  static Future<bool> show(
    BuildContext context, {
    bool createDirectly = false,
    bool activateExisting = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ActivationContent(
        createDirectly: createDirectly,
        activateExisting: activateExisting,
      ),
    );
    return result == true;
  }
}

class _ActivationContent extends ConsumerStatefulWidget {
  const _ActivationContent({
    required this.createDirectly,
    this.activateExisting = false,
  });

  final bool createDirectly;
  final bool activateExisting;

  @override
  ConsumerState<_ActivationContent> createState() => _ActivationContentState();
}

class _ActivationContentState extends ConsumerState<_ActivationContent> {
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _endCtrl = TextEditingController();

  String? _machineId;
  String? _error;
  bool _busy = false;

  /// Set once the code was accepted: the first day of the year it opens.
  DateTime? _validStart;

  @override
  void initState() {
    super.initState();
    _loadMachineId();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _endCtrl.dispose();
    super.dispose();
  }

  static String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _loadMachineId() async {
    try {
      final id = await ref.read(licenseServiceProvider).getMachineId();
      if (mounted) setState(() => _machineId = id);
    } catch (_) {
      if (mounted) setState(() => _machineId = '');
    }
  }

  Future<void> _submitCode() async {
    if (_busy) return;
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      setState(() => _error = tr('الصق رمز التفعيل الذي أرسلته Avalon.'));
      return;
    }
    final user = ref.read(authProvider).user;
    if (user == null) {
      setState(() => _error = tr('المستخدم غير مسجل الدخول'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(fiscalYearActivationServiceProvider).preflight(
            code,
            userId: user.id,
            userName: user.displayName.isEmpty ? user.username : user.displayName,
            activateExisting: widget.activateExisting,
          );
      if (!mounted) return;
      if (!r.ok) {
        setState(() => _error = r.message);
        return;
      }
      final p = r.payload!;
      final start = DateTime(p.fyStart.year, p.fyStart.month, p.fyStart.day);
      if (!widget.createDirectly) {
        // The grant is pending in memory; the caller opens its own create form.
        setState(() => _validStart = start);
        return;
      }
      _nameCtrl.text = 'السنة المالية ${start.year}';
      _endCtrl.text = _ymd(DateTime(start.year + 1, start.month, start.day - 1));
      setState(() => _validStart = start);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activateExisting() async {
    final start = _validStart;
    if (start == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(fiscalYearActivationServiceProvider).activatePendingYear(start);
      if (!mounted) return;
      AppToast.show(context, tr('تم تفعيل السنة المالية'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createYear() async {
    final start = _validStart;
    if (start == null || _busy) return;
    final name = _nameCtrl.text.trim();
    final parsed = DateTime.tryParse(_endCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = tr('أدخل اسم السنة المالية.'));
      return;
    }
    if (parsed == null) {
      setState(() => _error = tr('تاريخ النهاية غير صالح. اكتبه بالشكل 2027-12-31.'));
      return;
    }
    final end = DateTime(parsed.year, parsed.month, parsed.day, 23, 59, 59, 999);
    if (!end.isAfter(start)) {
      setState(() => _error = tr('تاريخ النهاية يجب أن يكون بعد تاريخ البداية.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(accountingRepositoryProvider);
      final yearId = await repo.createFiscalYear(
        name: name,
        startDate: start,
        endDate: end,
      );
      await repo.generatePeriodsForYear(yearId, start, end);
      if (!mounted) return;
      AppToast.show(
        context,
        tr('تم إنشاء السنة المالية {name} مع الفترات الشهرية', {'name': name}),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid = _validStart != null;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(PhosphorIconsBold.seal, color: AppColors.primary, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('رمز تفعيل السنة المالية'),
                style: GoogleFonts.cairo(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.activateExisting
                      ? tr('هذه السنة المالية أُنشئت تلقائياً وتنتظر رمز تفعيل من Avalon. أرسل إليها رقم تعريف هذا الجهاز لتصدر لك الرمز، ثم الصقه هنا.')
                      : tr('فتح سنة مالية جديدة يتطلب رمز تفعيل من Avalon. أرسل إليها رقم تعريف هذا الجهاز لتصدر لك الرمز، ثم الصقه هنا.'),
                  style: GoogleFonts.cairo(fontSize: FontScale.caption),
                ),
                const SizedBox(height: 12),
                _machineIdRow(),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('fy_activation_code_field'),
                  controller: _codeCtrl,
                  enabled: !valid && !_busy,
                  minLines: 3,
                  maxLines: 6,
                  keyboardType: TextInputType.multiline,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: tr('رمز التفعيل'),
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                if (valid) ..._validSection(),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    key: const Key('fy_activation_error'),
                    style: GoogleFonts.cairo(fontSize: FontScale.caption, color: AppColors.error),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: _actions(valid),
      ),
    );
  }

  Widget _machineIdRow() {
    final id = _machineId;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('رقم تعريف هذا الجهاز'),
                  style: GoogleFonts.cairo(fontSize: FontScale.micro, fontWeight: FontWeight.w600),
                ),
                SelectableText(
                  id == null ? '...' : (id.isEmpty ? '-' : id),
                  key: const Key('fy_activation_machine_id'),
                  textDirection: TextDirection.ltr,
                  style: GoogleFonts.cairo(fontSize: FontScale.bodySmall),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('fy_activation_copy_machine_id'),
            tooltip: tr('نسخ'),
            icon: const Icon(PhosphorIconsBold.copy, size: IconScale.action),
            onPressed: (id == null || id.isEmpty)
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: id));
                    if (mounted) {
                      AppToast.show(context, tr('تم نسخ رقم تعريف الجهاز'));
                    }
                  },
          ),
        ],
      ),
    );
  }

  List<Widget> _validSection() {
    final start = _validStart!;
    return [
      const SizedBox(height: 10),
      Text(
        tr('الرمز صالح لسنة تبدأ في {d}', {'d': _ymd(start)}),
        key: const Key('fy_activation_success'),
        style: GoogleFonts.cairo(
          fontSize: FontScale.bodySmall,
          fontWeight: FontWeight.w600,
          color: AppColors.success,
        ),
      ),
      if (widget.createDirectly) ...[
        const SizedBox(height: 12),
        TextField(
          key: const Key('fy_activation_name_field'),
          controller: _nameCtrl,
          decoration: InputDecoration(labelText: tr('اسم السنة')),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('fy_activation_end_field'),
          controller: _endCtrl,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: tr('إلى تاريخ (سنة-شهر-يوم)')),
        ),
      ],
    ];
  }

  List<Widget> _actions(bool valid) {
    return [
      TextButton(
        key: const Key('fy_activation_cancel'),
        onPressed: _busy
            ? null
            : () {
                // A code accepted but not used must not stay pending.
                if (valid) FiscalYearActivationGate.clear();
                Navigator.pop(context, false);
              },
        child: Text(tr('إلغاء')),
      ),
      if (!valid)
        ElevatedButton.icon(
          key: const Key('fy_activation_verify'),
          onPressed: _busy ? null : _submitCode,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(PhosphorIconsBold.sealCheck, size: IconScale.small),
          label: Text(tr('تحقق من الرمز'), style: GoogleFonts.cairo()),
        )
      else if (widget.activateExisting)
        ElevatedButton(
          key: const Key('fy_activation_activate_existing'),
          onPressed: _busy ? null : _activateExisting,
          child: Text(tr('تفعيل السنة المعلَّقة')),
        )
      else if (widget.createDirectly)
        ElevatedButton(
          key: const Key('fy_activation_create'),
          onPressed: _busy ? null : _createYear,
          child: Text(tr('إنشاء السنة المالية')),
        )
      else
        ElevatedButton(
          key: const Key('fy_activation_continue'),
          onPressed: _busy ? null : () => Navigator.pop(context, true),
          child: Text(tr('متابعة')),
        ),
    ];
  }
}
