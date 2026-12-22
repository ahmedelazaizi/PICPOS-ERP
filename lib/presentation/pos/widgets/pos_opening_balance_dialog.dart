import 'package:picpos_erp/core/i18n/tr.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../data/providers/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../picpos_shell/picpos_surface.dart';

/// Dialog to prompt for opening balance when starting a new shift.
/// Returns a double (the opening balance) or null if cancelled.
class PosOpeningBalanceDialog extends ConsumerStatefulWidget {
  final String userName;

  /// سببُ ظهورِ الديالوج الآن، حين لا يكون فتحَ ورديّةٍ اعتياديّاً عند الدخول.
  ///
  /// مثالُه: كاشيرٌ ضغط «تنفيذ المرتجع» فوجد ديالوجَ ورديّةٍ بلا مقدّمة —
  /// بدون سطرٍ يشرح، يبدو الأمرُ عطلاً لا إجراءً مطلوباً.
  final String? subtitle;

  const PosOpeningBalanceDialog({
    super.key,
    required this.userName,
    this.subtitle,
  });

  @override
  ConsumerState<PosOpeningBalanceDialog> createState() => _PosOpeningBalanceDialogState();
}

class _PosOpeningBalanceDialogState extends ConsumerState<PosOpeningBalanceDialog> {
  final _controller = TextEditingController(text: '0');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(PhosphorIconsBold.cashRegister, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
             Text(tr('افتتاح وردية جديدة')),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(PhosphorIconsBold.user, size: IconScale.small, color: AppColors.info),
                    const SizedBox(width: 8),
                    Text(
                      tr('الكاشير: {p0}', {'p0': widget.userName}),
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              if (widget.subtitle != null) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(PhosphorIconsBold.info,
                        size: IconScale.small, color: AppColors.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.subtitle!,
                        style: const TextStyle(color: AppColors.warning),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
               Text(
                tr('أدخل الرصيد الافتتاحي للصندوق:'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _controller,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.center,
                autofocus: true,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  suffixText: ref.watch(systemCurrencySettingProvider).asData?.value ?? '',
                  prefixIcon: const Icon(PhosphorIconsBold.money, color: AppColors.primary),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.primary, width: 2),
                  ),
                ),
                onSubmitted: (_) => _confirm(),
              ),
              const SizedBox(height: 8),
               Text(
                tr('يمكنك إدخال 0 إذا لم يكن هناك رصيد افتتاحي'),
                style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, null),
            child:  Text(tr('إلغاء')),
          ),
          ElevatedButton.icon(
            onPressed: _confirm,
            icon: const Icon(PhosphorIconsBold.play),
            label:  Text(tr('بدء الوردية')),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  void _confirm() {
    final amount = double.tryParse(_controller.text) ?? 0;
    Navigator.pop(context, amount);
  }
}
