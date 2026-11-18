import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart' show PicPosBlock, PicPosIcons, PicPosQuickAction;

import '../data/local_store.dart';
import '../l10n/strings.dart';
import '../state/app_controller.dart';
import 'collection_screen.dart';
import 'common.dart';
import 'return_screen.dart';
import 'sale_screen.dart';
import 'visit_actions.dart';

/// Customer card: balance (last synced + unsent docs), credit limit, actions.
class CustomerScreen extends StatelessWidget {
  const CustomerScreen({super.key, required this.customerGlobalId});
  final String customerGlobalId;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    return FutureBuilder(
      future: Future.wait([
        c.store.get(Kinds.customers, customerGlobalId),
        c.effectiveBalance(customerGlobalId),
      ]),
      builder: (context, snap) {
        final data = snap.data;
        final customer = data?[0] as Map<String, Object?>?;
        final balance = data?[1] as double?;
        return Scaffold(
          appBar: AppBar(title: Text('${customer?['name'] ?? ''}')),
          floatingActionButton: customer == null
              ? null
              : FloatingActionButton(
                  key: const Key('openSale'),
                  tooltip: s.t('newSale'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => SaleScreen(customerGlobalId: customerGlobalId),
                  )),
                  child: const Icon(Icons.receipt_long_outlined),
                ),
          body: customer == null || balance == null
              ? const Center(child: CircularProgressIndicator())
              : SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Builder(builder: (context) {
                        final limit = (customer['creditLimit'] as num? ?? 0).toDouble();
                        final over = limit > 0 && balance > limit;
                        return PicPosBlock(
                          title: s.t('balance'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InfoRow(s.t('balance'), money(balance), valueColor: over ? cs.error : null),
                              InfoRow(s.t('creditLimit'), limit > 0 ? money(limit) : s.t('noLimit')),
                              if (limit > 0) InfoRow(s.t('available'), money(limit - balance)),
                              const SizedBox(height: 4),
                              Text(s.t('pendingNote'), style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 12),
                      LayoutBuilder(builder: (context, constraints) {
                        final gap = 8.0;
                        final width = (constraints.maxWidth - gap * 2) / 3;
                        return Wrap(spacing: gap, runSpacing: gap, children: [
                          SizedBox(width: width, child: PicPosQuickAction(
                            icon: PicPosIcons.sale,
                            label: s.t('newSale'),
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => SaleScreen(customerGlobalId: customerGlobalId),
                            )),
                          )),
                          SizedBox(width: width, child: PicPosQuickAction(
                            icon: PicPosIcons.collection,
                            label: s.t('collect'),
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CollectionScreen(customerGlobalId: customerGlobalId),
                            )),
                          )),
                          SizedBox(width: width, child: PicPosQuickAction(
                            key: const Key('openReturn'),
                            icon: PicPosIcons.returns,
                            label: s.t('salesReturn'),
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => ReturnScreen(customerGlobalId: customerGlobalId),
                            )),
                          )),
                        ]);
                      }),
                      const SizedBox(height: 16),
                      // J3 — the cash customer is no route stop: no visit record.
                      if (!isCashCustomer(customer)) VisitActions(customerGlobalId: customerGlobalId),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
