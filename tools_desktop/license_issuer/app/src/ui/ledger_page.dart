import 'package:flutter/material.dart';

import '../app_state.dart';
import '../issuer_service.dart';
import '../ledger_reader.dart';
import 'theme.dart';

/// Table of every licence issued (from the ledger file). The ledger never holds
/// the licence itself, so the key cannot appear here.
class LedgerPage extends StatefulWidget {
  const LedgerPage({super.key, required this.controller, required this.active});
  final IssuerController controller;

  /// True while this tab is visible; the file is re-read each time it opens.
  final bool active;

  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> {
  final _search = TextEditingController();
  String? _editionFilter; // null = all
  LedgerReadResult _result = const LedgerReadResult();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(LedgerPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _reload();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_reload);
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    final path = widget.controller.ledgerPath;
    final result = path == null ? const LedgerReadResult() : readLedger(path);
    if (mounted) setState(() => _result = result);
  }

  List<LedgerEntry> get _filtered {
    final q = _search.text.trim().toLowerCase();
    return _result.entries.where((e) {
      if (_editionFilter != null && e.edition != _editionFilter) return false;
      if (q.isEmpty) return true;
      return [e.dateLabel, e.edition, IssueEdition.arabicOf(e.edition),
              e.machineId, e.reference, e.fingerprint]
          .any((v) => v.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.controller.ledgerPath;
    final rows = _filtered;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 24),
      children: [
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                      child: SectionTitle(
                          Icons.receipt_long_rounded, 'سجل التراخيص الصادرة')),
                  IconButton(
                    key: const ValueKey('ledger-refresh'),
                    tooltip: 'تحديث',
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('ledger-search'),
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'بحث بالمرجع أو رقم الجهاز أو البصمة',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      _chip('الكل', null),
                      _chip('لايت', IssueEdition.lite.wire),
                      _chip('كامل', IssueEdition.full.wire),
                    ],
                  ),
                ],
              ),
              if (path != null) ...[
                const SizedBox(height: 12),
                Text('الملف: $path',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 12, color: Brand.muted)),
              ],
              const SizedBox(height: 16),
              if (_result.error != null)
                Text(_result.error!,
                    style: const TextStyle(color: Brand.danger))
              else if (path == null)
                _empty(Icons.key_off_rounded,
                    'حدّد ملف المفتاح الخاص من «الإعدادات» ليظهر السجل.')
              else if (_result.entries.isEmpty)
                _empty(Icons.inbox_rounded, 'لا توجد تراخيص صادرة بعد.')
              else if (rows.isEmpty)
                _empty(Icons.search_off_rounded, 'لا نتائج مطابقة للبحث.')
              else
                _table(rows),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, String? value) => ChoiceChip(
        key: ValueKey('filter-${value ?? 'all'}'),
        label: Text(label),
        selected: _editionFilter == value,
        onSelected: (_) => setState(() => _editionFilter = value),
      );

  Widget _empty(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Column(
            children: [
              Icon(icon, size: 40, color: Brand.muted),
              const SizedBox(height: 8),
              Text(text, style: const TextStyle(color: Brand.muted)),
            ],
          ),
        ),
      );

  Widget _table(List<LedgerEntry> rows) {
    const head = TextStyle(fontWeight: FontWeight.w700, color: Brand.navy);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 640),
        child: DataTable(
          key: const ValueKey('ledger-table'),
          columnSpacing: 24,
          horizontalMargin: 12,
          headingRowColor: WidgetStatePropertyAll(
              Brand.primary.withValues(alpha: 0.06)),
          columns: const [
            DataColumn(label: Text('التاريخ (UTC)', style: head)),
            DataColumn(label: Text('الإصدار', style: head)),
            DataColumn(label: Text('رقم الجهاز', style: head)),
            DataColumn(label: Text('المرجع', style: head)),
            DataColumn(label: Text('البصمة', style: head)),
          ],
          rows: [
            for (final e in rows)
              DataRow(cells: [
                DataCell(Text(e.dateLabel, textDirection: TextDirection.ltr)),
                DataCell(Text(IssueEdition.arabicOf(e.edition))),
                DataCell(Text(e.machineId, textDirection: TextDirection.ltr)),
                DataCell(Text(e.reference)),
                DataCell(
                    Text(e.fingerprint, textDirection: TextDirection.ltr)),
              ]),
          ],
        ),
      ),
    );
  }
}
