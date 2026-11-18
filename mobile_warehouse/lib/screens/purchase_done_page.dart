import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../sync/wh_ops.dart';
import '../widgets/wh_page.dart';
import '../widgets/wh_widgets.dart' show ltr;
import 'purchase_invoice_page.dart';

/// Success (or "saved, will be sent") screen with the invoice number.
class PurchaseInvoiceDonePage extends StatelessWidget {
  const PurchaseInvoiceDonePage({super.key, required this.number, required this.saved, required this.ops});
  final String? number;
  final bool saved;
  final WhOps ops;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return WhPageScaffold(
      title: t('piTitle'),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(PicPosSpacing.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(saved ? Icons.cloud_queue : Icons.check_circle_outline, size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: PicPosSpacing.md),
            Text(saved ? t('piSavedTitle') : t('piDoneTitle'), key: const Key('pi.done.title'), style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: PicPosSpacing.sm),
            if (saved) Text(t('piSavedBody'), key: const Key('pi.done.saved'), textAlign: TextAlign.center),
            if (!saved && number != null) Text(t('piDoneNumber', {'n': ltr(number)}), key: const Key('pi.done.number'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: PicPosSpacing.xl),
            FilledButton(
              key: const Key('pi.done.new'),
              style: FilledButton.styleFrom(minimumSize: const Size(PicPosTargets.min, PicPosTargets.primary)),
              onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => PurchaseInvoicePage(ops: ops))),
              child: Text(t('piNewInvoice')),
            ),
            TextButton(key: const Key('pi.done.close'), onPressed: () => Navigator.pop(context), child: Text(t('confirm'))),
          ]),
        ),
      ),
    );
  }
}
