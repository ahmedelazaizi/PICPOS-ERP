part of 'loyalty_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// TRANSACTIONS TAB
// ═══════════════════════════════════════════════════════════════════════════

class _TransactionsTab extends StatefulWidget {
  final WidgetRef ref;
  final String searchQuery;
  const _TransactionsTab({required this.ref, this.searchQuery = ''});
  @override
  State<_TransactionsTab> createState() => _TransactionsTabState();
}

class _TransactionsTabState extends State<_TransactionsTab> {
  String _filterType = 'all'; // all, earn, redeem, adjust, expire

  @override
  Widget build(BuildContext context) {
    final repo = widget.ref.watch(loyaltyRepositoryProvider);
    final partiesRepo = widget.ref.watch(partiesRepositoryProvider);
    final dateFormat = DateFormat('yyyy/MM/dd hh:mm a', 'ar');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(
                PhosphorIconsBold.clockCounterClockwise,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
               Text(
                tr('سجل حركات النقاط'),
                style: const TextStyle(fontSize: FontScale.section, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              // Filter chips
              SegmentedButton<String>(
                segments:  [
                  ButtonSegment(value: 'all', label: Text(tr('الكل'))),
                  ButtonSegment(value: 'earn', label: Text(tr('كسب'))),
                  ButtonSegment(value: 'redeem', label: Text(tr('استبدال'))),
                  ButtonSegment(value: 'adjust', label: Text(tr('تعديل'))),
                  ButtonSegment(value: 'reverse', label: Text(tr('عكس'))),
                ],
                selected: {_filterType},
                onSelectionChanged: (v) =>
                    setState(() => _filterType = v.first),
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStatePropertyAll(
                    TextStyle(fontSize: FontScale.caption),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<LoyaltyTransaction>>(
            future: repo.getTransactions(type: _filterType),
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final txs = snapshot.data!;
              if (txs.isEmpty) {
                return Center(
                  child: Text(
                    _filterType == 'all'
                        ? tr('لا توجد حركات')
                        : tr('لا توجد حركات من نوع {p0}', {'p0': _typeName(_filterType)}),
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: txs.length,
                itemBuilder: (context, i) {
                  final tx = txs[i];
                  final pts = loyaltySignedPoints(tx.type, tx.points, tx.saleId);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: _typeColor(tx.type).withValues(
                          alpha: 0.1,
                        ),
                        child: Icon(
                          _typeIcon(tx.type),
                          color: _typeColor(tx.type),
                        ),
                      ),
                      title: Row(
                        children: [
                          Text(_typeName(tx.type)),
                          const SizedBox(width: 8),
                          // Show customer name
                          Expanded(
                            child: FutureBuilder<Party?>(
                              future: partiesRepo.getPartyById(tx.customerId),
                              builder: (ctx, snap) => Text(
                                snap.data?.name ?? '',
                                style: const TextStyle(
                                  fontSize: FontScale.caption,
                                  color: Colors.grey,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        tx.notes ?? dateFormat.format(tx.createdAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(
                        '${pts > 0 ? "+" : ""}$pts',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: FontScale.title,
                          color: pts > 0 ? Colors.green : AppColors.error,
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }



  IconData _typeIcon(String t) => switch (t) {
    'earn' => PhosphorIconsBold.plus,
    'redeem' => PhosphorIconsBold.arrowsCounterClockwise,
    'expire' => PhosphorIconsBold.clockCountdown,
    'adjust' => PhosphorIconsBold.pencilSimple,
    'reverse' => PhosphorIconsBold.arrowUUpLeft,
    'earn_pending' => PhosphorIconsBold.hourglass,
    'pending_release' => PhosphorIconsBold.lockOpen,
    'pending_cancel' => PhosphorIconsBold.arrowUUpLeft,
    _ => PhosphorIconsBold.circle,
  };

  Color _typeColor(String t) => switch (t) {
    'earn' => Colors.green,
    'redeem' => Colors.orange,
    'expire' => AppColors.error,
    'adjust' => Colors.blue,
    'reverse' => AppColors.error,
    'earn_pending' => Colors.amber,
    'pending_release' => Colors.green,
    'pending_cancel' => AppColors.error,
    _ => Colors.grey,
  };

  String _typeName(String t) => switch (t) {
    'earn' => tr('كسب نقاط'),
    'redeem' => tr('استبدال'),
    'expire' => tr('انتهاء صلاحية'),
    'adjust' => tr('تعديل يدوي'),
    'reverse' => tr('عكس نقاط'),
    'earn_pending' => tr('نقاط معلّقة'),
    'pending_release' => tr('تحرير نقاط معلّقة'),
    'pending_cancel' => tr('إلغاء نقاط معلّقة'),
    _ => tr('تعديل'),
  };
}
