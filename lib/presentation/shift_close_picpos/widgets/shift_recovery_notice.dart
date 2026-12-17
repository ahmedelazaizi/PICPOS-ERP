import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';

/// Shown when the loaded shift was opened from a cashier phone: an ordinary
/// close is refused, so the screen says so up front. Only a manager holding
/// the force-close permission ([canRecover]) gets the button.
class ShiftRecoveryNotice extends StatelessWidget {
  const ShiftRecoveryNotice({
    super.key,
    required this.canRecover,
    required this.onOpen,
  });
  final bool canRecover;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('shift_recovery_notice'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'هذه الوردية فُتحت من هاتف كاشير ولا تُغلق من هنا: استخدم الإغلاق بالاسترداد (مدير)',
            ),
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          if (canRecover) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('shift_recovery_open'),
              onPressed: onOpen,
              child: Text(tr('فتح الإغلاق بالاسترداد')),
            ),
          ],
        ],
      ),
    );
  }
}
