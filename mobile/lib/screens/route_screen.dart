import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart' show AmountText, PicPosIcons;

import '../l10n/strings.dart';
import '../state/app_controller.dart';
import 'common.dart';
import 'customer_screen.dart';
import 'visit_actions.dart';

class _RouteRow {
  _RouteRow(this.customer, this.balance, this.visit);
  final Map<String, Object?> customer;
  final double balance;
  final (VisitState, String?) visit;
  bool get visited => visit.$1 != VisitState.planned;
}

/// Today's route: customers in route sequence with visit status
/// (planned / visited / no sale + reason).
class RouteScreen extends StatelessWidget {
  const RouteScreen({super.key});

  Future<List<_RouteRow>> _load(BuildContext context) async {
    final c = AppScope.of(context);
    return [
      for (final cu in await c.routeCustomers())
        _RouteRow(cu, await c.effectiveBalance(cu['globalId'] as String), await c.visitState(cu['globalId'] as String)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    AppScope.of(context); // rebuild on controller changes
    return FutureBuilder<List<_RouteRow>>(
      future: _load(context),
      builder: (context, snap) {
        final rows = snap.data;
        if (rows == null) return const Center(child: CircularProgressIndicator());
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final r = rows[i];
            // J3 — the system cash customer is on every route: no stop, no visit.
            final cash = isCashCustomer(r.customer);
            return Card(
              child: ListTile(
                minTileHeight: 64,
                leading: CircleAvatar(
                  backgroundColor: r.visited ? cs.primaryContainer : cs.surfaceContainerHighest,
                  child: cash ? const Icon(PicPosIcons.customers) : Text('${r.customer['sequence'] ?? i + 1}'),
                ),
                title: Text(cash ? s.t('cashCustomer') : '${r.customer['name']}'),
                subtitle: cash
                    ? Text(s.t('everyRoute'))
                    : Wrap(
                        spacing: 4,
                        children: [
                          Text('${s.t('balance')}: '),
                          AmountText(money(r.balance), style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                trailing: cash ? null : VisitChip(r.visit.$1, r.visit.$2),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => CustomerScreen(customerGlobalId: r.customer['globalId'] as String),
                )),
              ),
            );
          },
        );
      },
    );
  }
}
