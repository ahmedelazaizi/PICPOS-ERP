import 'package:flutter/material.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/theme/app_colors.dart';

/// Arabic label of a transfer document state (`wh_mobile_docs.state`).
String transferStateLabel(String state) => switch (state) {
      'draft' => tr('مسودة'),
      'requested' => tr('طلب تحويل'),
      'approved' => tr('معتمد'),
      'in_transit' => tr('قيد الطريق'),
      'received' => tr('تم الاستلام'),
      'received_short' => tr('استلام جزئي'),
      'closed' => tr('مغلق'),
      'rejected' => tr('مرفوض'),
      'cancelled' => tr('ملغى'),
      'legacy_done' => tr('تحويل فوري منفَّذ'),
      _ => state,
    };

/// Position of [state] on the five-step bar; -1 = not started (the form).
int transferStepOf(String state) => switch (state) {
      'requested' || 'rejected' || 'cancelled' => 0,
      'approved' => 1,
      'in_transit' => 2,
      'received' || 'received_short' => 3,
      'closed' => 4,
      _ => -1,
    };

/// «طلب تحويل ← اعتماد ← قيد الطريق ← استلام ← إغلاق». A rejected / cancelled
/// document stops at step one and says why in red.
class TransferStatusBar extends StatelessWidget {
  const TransferStatusBar({super.key, required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    final step = transferStepOf(state);
    final dead = state == 'rejected' || state == 'cancelled';
    final steps = [
      tr('طلب تحويل'),
      tr('اعتماد'),
      tr('قيد الطريق'),
      state == 'received_short' ? tr('استلام جزئي') : tr('استلام'),
      tr('إغلاق'),
    ];
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: transferStateLabel(state),
      child: Row(
        key: const ValueKey('transfer-status-bar'),
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: dead && i == 0
                        ? AppColors.error
                        : i <= step
                            ? primary
                            : Colors.grey.shade300,
                    child: Icon(
                      dead && i == 0 ? Icons.close : (i <= step ? Icons.check : Icons.circle),
                      size: IconScale.compact,
                      color: i <= step ? Colors.white : Colors.grey.shade500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dead && i == 0 ? transferStateLabel(state) : steps[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: FontScale.caption,
                      fontWeight: i == step ? FontWeight.bold : FontWeight.normal,
                      color: dead && i == 0 ? AppColors.error : null,
                    ),
                  ),
                ],
              ),
            ),
            if (i < steps.length - 1)
              Container(
                width: 24,
                height: 2,
                margin: const EdgeInsets.only(bottom: 18),
                color: i < step ? primary : Colors.grey.shade300,
              ),
          ],
        ],
      ),
    );
  }
}
