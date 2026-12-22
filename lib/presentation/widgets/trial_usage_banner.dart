import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/trial/trial_limits.dart';
import '../../core/trial/trial_state.dart';
import '../../data/providers/providers.dart';
import 'dialogs/trial_limit_dialog.dart';

/// Live trial usage, derived from the database (survives restarts).
final trialUsageProvider = StreamProvider.autoDispose<TrialUsage>((ref) async* {
  final db = ref.watch(databaseProvider);
  yield await db.trialUsage();
  await for (final _ in db.tableUpdates(
    TableUpdateQuery.onAllTables([
      db.journalEntries,
      db.salesInvoices,
      db.purchaseInvoices,
      db.products,
    ]),
  )) {
    yield await db.trialUsage();
  }
});

/// «نسخة تجريبية — المتبقي: قيود X · فواتير Y · أصناف Z» — persistent strip at
/// the top of the app shell; hidden once the system is activated. While
/// mounted it also wires [TrialEnforcer.onLimitReached] to the limit dialog.
class TrialUsageBanner extends ConsumerStatefulWidget {
  const TrialUsageBanner({super.key});

  @override
  ConsumerState<TrialUsageBanner> createState() => _TrialUsageBannerState();
}

class _TrialUsageBannerState extends ConsumerState<TrialUsageBanner> {
  DateTime? _lastDialog;
  late final void Function(TrialLimitException) _hook;

  @override
  void initState() {
    super.initState();
    _hook = (e) {
      if (!mounted) return;
      final now = DateTime.now();
      // One dialog per burst (a phone outbox may retry many writes).
      if (_lastDialog != null &&
          now.difference(_lastDialog!) < const Duration(seconds: 5)) {
        return;
      }
      _lastDialog = now;
      showTrialLimitDialogIfNeeded(context, e);
    };
    TrialEnforcer.onLimitReached = _hook;
  }

  @override
  void dispose() {
    if (identical(TrialEnforcer.onLimitReached, _hook)) {
      TrialEnforcer.onLimitReached = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!TrialState.limitsActive) return const SizedBox.shrink();
    final usage = ref.watch(trialUsageProvider).value;
    if (usage == null) return const SizedBox.shrink();
    final p = TrialState.activePolicy;
    String left(int? max, int used) =>
        max == null ? '∞' : '${(max - used).clamp(0, max)}';
    final entries = left(p.maxJournalEntries, usage.journalEntries);
    final invoices = left(p.maxInvoices, usage.invoices);
    final products = left(p.maxProducts, usage.products);
    final exhausted = [entries, invoices, products].contains('0');
    return Container(
      key: const ValueKey('trial_usage_banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      color: exhausted ? const Color(0xFFB71C1C) : const Color(0xFFE65100),
      child: Text(
        tr('نسخة تجريبية — المتبقي: قيود {entries} · فواتير {invoices} · أصناف {products}', {
          'entries': entries,
          'invoices': invoices,
          'products': products,
        }),
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: FontScale.caption,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
