import 'package:picpos_erp/presentation/widgets/picpos_date_range_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/design_system/type_scale.dart';
import '../../data/providers/desk_transfer_provider.dart';
import 'transfer_actions.dart';
import 'transfer_document_dialog.dart';
import '../../services/inventory/legacy_transfer_docs.dart' show kLegacyTransferState;
import 'transfer_error_text.dart';
import 'transfer_state_banner.dart';
import 'transfer_status_bar.dart';

const _kStates = [
  'requested', 'approved', 'in_transit', 'received', 'received_short', 'closed', 'rejected', 'cancelled',
  kLegacyTransferState,
];

/// «قائمة التحويلات»: the transfer documents with status / warehouse / date
/// filters and the actions each row offers to the signed-in user.
class TransferDocumentsView extends ConsumerStatefulWidget {
  const TransferDocumentsView({
    super.key,
    required this.canTransfer,
    required this.canApprove,
    required this.isAdmin,
    required this.userId,
    required this.warehouseNames,
  });
  final bool canTransfer, canApprove, isAdmin;
  final int userId;
  final Map<int, String> warehouseNames;

  @override
  ConsumerState<TransferDocumentsView> createState() => _TransferDocumentsViewState();
}

class _TransferDocumentsViewState extends ConsumerState<TransferDocumentsView> {
  String? _state;
  int? _warehouse;
  DateTimeRange? _range;
  late Future<List<Map<String, Object?>>> _docs;

  @override
  void initState() {
    super.initState();
    _docs = _load();
  }

  /// مستنداتُ دورة الموافقة + التحويلاتُ الفوريّة القديمة في قائمةٍ واحدة.
  Future<List<Map<String, Object?>>> _load() async {
    final to = _range?.end.add(const Duration(days: 1));
    final onlyLegacy = _state == kLegacyTransferState;
    final docs = onlyLegacy
        ? const <Map<String, Object?>>[]
        : await ref.read(deskTransferGatewayProvider).list(
              states: _state == null ? null : [_state!],
              warehouseId: _warehouse,
              from: _range?.start,
              to: to,
            );
    // الفلترُ بحالةٍ معيّنة لا يشمل الفوريّ إلّا إن اختير «فوري».
    if (_state != null && _state != kLegacyTransferState) return docs;
    final legacy = await ref.read(legacyTransferDocsProvider)(
      warehouseId: _warehouse,
      from: _range?.start,
      to: to,
    );
    final all = [...docs, ...legacy];
    all.sort((a, b) => ((b['createdAt'] as num?) ?? 0).compareTo((a['createdAt'] as num?) ?? 0));
    return all;
  }

  void _reload() => setState(() => _docs = _load());

  String _day(Object? ms) {
    if (ms is! num) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.warehouseNames;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 200,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('state-$_state'),
            isExpanded: true,
            initialValue: _state,
            decoration: InputDecoration(labelText: tr('الحالة'), isDense: true, border: const OutlineInputBorder()),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(tr('الكل'))),
              for (final s in _kStates) DropdownMenuItem<String?>(value: s, child: Text(transferStateLabel(s))),
            ],
            onChanged: (v) {
              _state = v;
              _reload();
            },
          ),
        ),
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<int?>(
            key: ValueKey('wh-$_warehouse'),
            isExpanded: true,
            initialValue: _warehouse,
            decoration: InputDecoration(labelText: tr('المستودع'), isDense: true, border: const OutlineInputBorder()),
            items: [
              DropdownMenuItem<int?>(value: null, child: Text(tr('كل المستودعات'))),
              for (final e in names.entries) DropdownMenuItem<int?>(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) {
              _warehouse = v;
              _reload();
            },
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range, size: IconScale.action),
          label: Text(_range == null ? tr('كل التواريخ') : '${_day(_range!.start.millisecondsSinceEpoch)} → ${_day(_range!.end.millisecondsSinceEpoch)}'),
          onPressed: () async {
            final r = await showPicposDateRangePicker(
              context,
              firstDate: DateTime(2020),
              lastDate: DateTime.now().add(const Duration(days: 1)),
            );
            if (r != null) {
              _range = r;
              _reload();
            }
          },
        ),
        if (_range != null)
          IconButton(
            tooltip: tr('مسح التاريخ'),
            icon: const Icon(Icons.clear),
            onPressed: () {
              _range = null;
              _reload();
            },
          ),
        IconButton(tooltip: tr('تحديث'), icon: const Icon(Icons.refresh), onPressed: _reload),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: FutureBuilder<List<Map<String, Object?>>>(
          future: _docs,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (snap.hasError) return Center(child: Text(transferErrorText(snap.error!)));
            final docs = snap.data ?? const [];
            if (docs.isEmpty) return Center(child: Text(tr('لا توجد تحويلات')));
            return SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    DataColumn(label: Text(tr('التاريخ'))),
                    DataColumn(label: Text(tr('من'))),
                    DataColumn(label: Text(tr('إلى'))),
                    DataColumn(label: Text(tr('الحالة'))),
                    DataColumn(label: Text(tr('الأصناف')), numeric: true),
                    DataColumn(label: Text(tr('الإجراءات'))),
                  ],
                  rows: [for (final d in docs) _row(context, d)],
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  DataRow _row(BuildContext context, Map<String, Object?> d) {
    final names = widget.warehouseNames;
    final actions = transferActionsFor(d,
        canTransfer: widget.canTransfer, canApprove: widget.canApprove, isAdmin: widget.isAdmin, userId: widget.userId);
    return DataRow(cells: [
      DataCell(Text(_day(d['createdAt']))),
      DataCell(Text(names[(d['warehouseId'] as num?)?.toInt()] ?? '#${d['warehouseId']}')),
      DataCell(Text(names[(d['toWarehouseId'] as num?)?.toInt()] ?? '#${d['toWarehouseId']}')),
      DataCell(Tooltip(
        message: transferStateInfo('${d['state']}').stockEffect,
        child: Chip(
          key: ValueKey('state-chip-${d['globalId']}'),
          visualDensity: VisualDensity.compact,
          label: Text(transferStateLabel('${d['state']}')),
        ),
      )),
      DataCell(Text('${(d['lines'] as List?)?.length ?? 0}')),
      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: tr('تفاصيل'),
          icon: const Icon(Icons.visibility_outlined),
          onPressed: () async {
            final changed = await showDialog<bool>(
              context: context,
              builder: (_) => TransferDocumentDialog(
                doc: d,
                warehouseNames: names,
                canTransfer: widget.canTransfer,
                canApprove: widget.canApprove,
                isAdmin: widget.isAdmin,
                userId: widget.userId,
              ),
            );
            if (changed == true) _reload();
          },
        ),
        for (final a in actions)
          IconButton(
            tooltip: a.label,
            icon: Icon(a.icon, color: a.danger ? Colors.red : null),
            onPressed: () async {
              if (await runTransferAction(context, ref, d, a.action)) _reload();
            },
          ),
      ])),
    ]);
  }
}
