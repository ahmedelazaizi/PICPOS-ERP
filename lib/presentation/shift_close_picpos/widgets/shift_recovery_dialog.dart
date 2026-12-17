import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/database/database.dart' show kForceCloseReasonMinLength;
import '../../../data/providers/shift_recovery_provider.dart';
import '../../../domain/repositories/treasury_repository.dart';
import '../../pos/providers/pos_closing_controller.dart';
import 'shift_recovery_figures_panel.dart';

class ShiftRecoveryDialog extends ConsumerStatefulWidget {
  const ShiftRecoveryDialog({super.key});
  @override
  ConsumerState<ShiftRecoveryDialog> createState() =>
      _ShiftRecoveryDialogState();
}

class _ShiftRecoveryDialogState extends ConsumerState<ShiftRecoveryDialog> {
  final _form = GlobalKey<FormState>();
  final _cash = TextEditingController();
  final _reason = TextEditingController();
  ShiftData? _shift;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _cash.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (!_form.currentState!.validate() || _shift == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(shiftRecoveryCloseProvider)(
        _shift!,
        double.parse(_cash.text.trim()),
        _reason.text.trim(),
      );
      ref.invalidate(posClosingControllerProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = '$error';
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('إغلاق قسري لوردية جهاز سابق')),
    content: SizedBox(
      width: 480,
      child: ref
          .watch(recoverableShiftsProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Text('$error'),
            data: (shifts) => Form(
              key: _form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(
                        'عُدّ النقد فعلياً. سيُقيّد الفرق على صاحب الوردية ويُعطّل الجهاز السابق.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (shifts.isEmpty)
                      Text(tr('لا توجد ورديات تحتاج إغلاقاً')),
                    DropdownButtonFormField<ShiftData>(
                      initialValue: _shift,
                      isExpanded: true,
                      items: shifts
                          .map(
                            (shift) => DropdownMenuItem(
                              value: shift,
                              child: Text(
                                '#${shift.id} — ${tr('المستخدم')} #${shift.userId}',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (shift) => setState(() => _shift = shift),
                      validator: (shift) =>
                          shift == null ? tr('اختر الوردية') : null,
                    ),
                    if (_shift != null) ...[
                      const SizedBox(height: 8),
                      ShiftRecoveryFiguresPanel(shiftId: _shift!.id),
                    ],
                    TextFormField(
                      controller: _cash,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: tr('النقد المعدود فعلياً (JOD)'),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (text) {
                        final cash = double.tryParse(text?.trim() ?? '');
                        return cash == null ||
                                !cash.isFinite ||
                                cash < 0 ||
                                !RegExp(
                                  r'^\d+(\.\d{1,3})?$',
                                ).hasMatch(text!.trim())
                            ? tr(
                                'أدخل مبلغاً نقدياً معدوداً بثلاث خانات كحد أقصى',
                              )
                            : null;
                      },
                    ),
                    TextFormField(
                      controller: _reason,
                      enabled: !_busy,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: tr('سبب الإغلاق القسري'),
                      ),
                      validator: (text) =>
                          (text?.trim().length ?? 0) < kForceCloseReasonMinLength
                          ? tr('السبب المكتوب إلزامي (3 أحرف على الأقل)')
                          : null,
                    ),
                    if (_error != null)
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: Text(tr('إلغاء')),
      ),
      FilledButton(
        onPressed:
            _busy ||
                (ref.watch(recoverableShiftsProvider).value?.isEmpty ?? true)
            ? null
            : _close,
        child: Text(tr('إغلاق بعد العدّ الفعلي')),
      ),
    ],
  );
}
