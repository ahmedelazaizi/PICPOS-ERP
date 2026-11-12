import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../services/stranded_outbox_triage.dart';

/// Shown in the sync screen when boot triage moved stranded outbox rows
/// (left from a client -> server/standalone flip) to the dead-letter list.
class StrandedOutboxBanner extends StatelessWidget {
  const StrandedOutboxBanner({super.key, this.count});

  /// Injected in tests; defaults to the live triage result.
  final ValueNotifier<int>? count;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: count ?? StrandedOutboxTriage.deadLetteredByTriage,
      builder: (context, n, _) {
        if (n <= 0) return const SizedBox.shrink();
        return Container(
          key: const ValueKey('stranded-outbox-banner'),
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          color: Colors.orange.shade100,
          child: Text(
            tr('نُقل {p0} صف عالق إلى الفشل النهائي ولم يُحذف — مراجعة/حذف الصفوف العالقة',
                {'p0': n}),
            textDirection: TextDirection.rtl,
          ),
        );
      },
    );
  }
}
