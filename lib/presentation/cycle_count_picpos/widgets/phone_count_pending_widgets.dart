// T2: counts submitted from the warehouse phones waiting for approval on the
// desktop — the list and the review/approve dialog. Approval and recount go
// through ICycleCountRepository → the same WhCountService the phone API uses.
import 'package:picpos_erp/core/utils/time_display.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/phone_count_models.dart';
import '../../../domain/repositories/cycle_count_repository.dart';

final _n = NumberFormat('#,##0.00', 'en');
String _signed(double v) => '${v > 0 ? '+' : ''}${_n.format(v)}';
Color _varColor(double v) => v.abs() < 0.0005 ? Colors.grey : (v > 0 ? Colors.green : AppColors.error);

/// «بانتظار الاعتماد»: one card per task with submitted phone counts.
class PhoneCountPendingList extends StatelessWidget {
  const PhoneCountPendingList({super.key, required this.items, required this.onReview, required this.onRefresh});
  final List<PhoneCountSummary> items;
  final void Function(PhoneCountSummary) onReview;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('لا توجد عمليات جرد من الهاتف بانتظار الاعتماد'), key: const Key('cc.pending.empty')),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: onRefresh, icon: const Icon(Icons.refresh), label: Text(tr('تحديث'))),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: items.length,
        itemBuilder: (_, i) {
          final s = items[i];
          return Card(
            key: Key('cc.pending.${s.taskId}'),
            child: ListTile(
              title: Text('${s.warehouseName} — ${DateFormat('yyyy/MM/dd').format(s.taskDate)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Wrap(spacing: 16, runSpacing: 4, children: [
                Text(tr('العدّاد: {p0}', {'p0': s.counterNames.join('، ')})),
                Text(tr('البنود: {p0}', {'p0': s.lineCount})),
                Text(tr('فرق الكمية: {p0}', {'p0': _signed(s.varianceQty)}),
                    style: TextStyle(color: _varColor(s.varianceQty))),
                Text(tr('فرق القيمة: {p0}', {'p0': _signed(s.varianceValue)}),
                    style: TextStyle(color: _varColor(s.varianceValue))),
                if (s.recountNeeded)
                  Text(tr('يلزم عدّ ثانٍ'), style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w700)),
                if (s.submittedAt != null) Text(formatDateClock(s.submittedAt!, datePattern: 'yyyy/MM/dd'), style: theme.textTheme.bodySmall),
              ]),
              trailing: FilledButton(
                key: Key('cc.pending.review.${s.taskId}'),
                onPressed: () => onReview(s),
                child: Text(tr('مراجعة')),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Review dialog: expected / counted / variance / cost value per line, a
/// comment, «طلب إعادة العدّ» (whole task) and «اعتماد». Pops `'approved'`,
/// `'recount'` or null.
class PhoneCountReviewDialog extends StatefulWidget {
  const PhoneCountReviewDialog({
    super.key,
    required this.repo,
    required this.userId,
    required this.taskId,
    required this.canApprove,
  });
  final ICycleCountRepository repo;
  final int userId;
  final int taskId;
  final bool canApprove;

  @override
  State<PhoneCountReviewDialog> createState() => _PhoneCountReviewDialogState();
}

class _PhoneCountReviewDialogState extends State<PhoneCountReviewDialog> {
  PhoneCountReview? _review;
  String? _error;
  bool _busy = false;
  final _comment = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.repo.getPhoneCountReview(widget.userId, widget.taskId).then((r) {
      if (mounted) setState(() => _review = r);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = '$e');
    });
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String result) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e'; // CycleCountRefused.toString() is its Arabic message
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _review;
    return AlertDialog(
      title: Text(tr('مراجعة جرد الهاتف')),
      content: SizedBox(
        width: 720,
        child: r == null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: _error != null
                      ? Text(_error!, key: const Key('cc.review.error'), style: const TextStyle(color: AppColors.error))
                      : const CircularProgressIndicator(),
                ),
              )
            : SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('${r.summary.warehouseName} — ${tr('العدّاد: {p0}', {'p0': r.summary.counterNames.join('، ')})}'),
                  const SizedBox(height: 8),
                  DataTable(
                    columnSpacing: 16,
                    columns: [
                      DataColumn(label: Text(tr('الصنف'))),
                      DataColumn(label: Text(tr('المتوقع')), numeric: true),
                      DataColumn(label: Text(tr('المعدود')), numeric: true),
                      DataColumn(label: Text(tr('الفرق')), numeric: true),
                      DataColumn(label: Text(tr('قيمة الفرق')), numeric: true),
                    ],
                    rows: [
                      for (final l in r.lines)
                        DataRow(cells: [
                          DataCell(Text(l.name + (l.movementsSinceCount > 0 ? ' ⚠' : ''))),
                          DataCell(Text(_n.format(l.expected))),
                          DataCell(Text(l.counted == null ? '—' : _n.format(l.counted))),
                          DataCell(Text(l.variance == null ? '—' : _signed(l.variance!),
                              style: TextStyle(color: l.variance == null ? null : _varColor(l.variance!)))),
                          DataCell(Text(l.varianceValue == null ? '—' : _signed(l.varianceValue!))),
                        ]),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr('الإجمالي — الكمية: {p0} | القيمة: {p1}',
                        {'p0': _signed(r.summary.varianceQty), 'p1': _signed(r.summary.varianceValue)}),
                    key: const Key('cc.review.totals'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (r.lines.any((l) => l.movementsSinceCount > 0))
                    Text(tr('⚠ توجد حركات مخزون بعد العدّ لبعض الأصناف؛ يُنصح بإعادة العدّ'),
                        style: const TextStyle(color: Colors.orange)),
                  if (r.summary.recountNeeded)
                    Text(tr('يلزم عدّ ثانٍ بعدّاد آخر قبل الاعتماد'), key: const Key('cc.review.recountNeeded'), style: const TextStyle(color: Colors.orange)),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('cc.review.comment'),
                    controller: _comment,
                    decoration: InputDecoration(labelText: tr('ملاحظة / سبب إعادة العدّ'), border: const OutlineInputBorder(), isDense: true),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!, key: const Key('cc.review.error'), style: const TextStyle(color: AppColors.error)),
                    ),
                ]),
              ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(tr('إغلاق'))),
        OutlinedButton(
          key: const Key('cc.review.recount'),
          onPressed: (r == null || _busy || !widget.canApprove)
              ? null
              : () => _run(() => widget.repo.requestPhoneRecount(widget.userId, widget.taskId, reason: _comment.text.trim()), 'recount'),
          child: Text(tr('طلب إعادة العدّ')),
        ),
        FilledButton(
          key: const Key('cc.review.approve'),
          onPressed: (r == null || _busy || !widget.canApprove || r.summary.recountNeeded)
              ? null
              : () => _run(() => widget.repo.finalizeCycleCountTask(widget.taskId, approverUserId: widget.userId), 'approved'),
          style: FilledButton.styleFrom(backgroundColor: Colors.green),
          child: Text(tr('اعتماد وتعديل المخزون')),
        ),
      ],
    );
  }
}
