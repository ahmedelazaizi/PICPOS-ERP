import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/theme/app_colors.dart';

/// One goods line as the transfer screens show it.
class TransferGoodsRow {
  TransferGoodsRow({
    required this.productId,
    required this.name,
    required this.quantity,
    this.lot = '',
    this.available,
    this.inTransit = 0,
    this.received = 0,
  });
  final int productId;
  final String name;
  final String lot; // batch / lot label ('' = untracked)
  final double? available; // at the source (location); null = unknown
  double quantity;
  final double inTransit;
  final double received;
}

String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

/// الصنف | الدفعة/التشغيلة | المتاح بالمصدر | الكمية المحوّلة | قيد الطريق | المستلم.
/// Editable in the form (quantity field, delete); read-only on a document.
class TransferGoodsTable extends StatelessWidget {
  const TransferGoodsTable({super.key, required this.rows, this.editable = false, this.onQty, this.onRemove});
  final List<TransferGoodsRow> rows;
  final bool editable;
  final void Function(int index, double qty)? onQty;
  final void Function(int index)? onRemove;

  /// دون هذا العرض (بجانب عمود المستند عند 1100) تُلفّ العناوينُ سطرين
  /// وتضيق الأعمدةُ كي يبقى «حذف» داخل الإطار.
  static const double _compactWidth = 780;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) =>
            _table(context, constraints.maxWidth < _compactWidth),
      );

  Widget _table(BuildContext context, bool compact) {
    Widget fit(Widget child, double width) => compact
        ? ConstrainedBox(constraints: BoxConstraints(maxWidth: width), child: child)
        : child;
    Widget head(String label, [double width = 64]) =>
        fit(Text(label, maxLines: 2), width);
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: compact ? 10 : null,
          horizontalMargin: compact ? 8 : null,
          columns: [
            DataColumn(label: head(tr('الصنف'), 120)),
            DataColumn(label: head(tr('الدفعة / التشغيلة'), 84)),
            DataColumn(label: head(tr('المتاح بالمصدر')), numeric: true),
            DataColumn(label: head(tr('الكمية المحولة'), 92)),
            DataColumn(label: head(tr('قيد الطريق')), numeric: true),
            DataColumn(label: head(tr('المستلم')), numeric: true),
            if (editable) DataColumn(label: head(tr('حذف'))),
          ],
          rows: [
            for (var i = 0; i < rows.length; i++)
              DataRow(cells: [
                DataCell(fit(Text(rows[i].name, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.bold)), 120)),
                DataCell(fit(Text(rows[i].lot.isEmpty ? '—' : rows[i].lot, maxLines: 2), 84)),
                DataCell(Text(rows[i].available == null ? '—' : _n(rows[i].available!))),
                DataCell(editable ? _qtyField(i, compact ? 92 : 130) : Text(_n(rows[i].quantity))),
                DataCell(Text(_n(rows[i].inTransit))),
                DataCell(Text(_n(rows[i].received))),
                if (editable)
                  DataCell(IconButton(
                    tooltip: tr('حذف'),
                    icon: const Icon(PhosphorIconsBold.trash, color: AppColors.error),
                    onPressed: () => onRemove?.call(i),
                  )),
              ]),
          ],
        ),
      ),
    );
  }
  Widget _qtyField(int i, double width) {
    final r = rows[i];
    final over = r.available != null && r.quantity > r.available! + 1e-9;
    return SizedBox(
      width: width,
      child: TextFormField(
        key: ValueKey('qty-${r.productId}'),
        initialValue: _n(r.quantity),
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        decoration: InputDecoration(
          isDense: true,
          errorText: over ? tr('أكبر من المتاح') : null,
          errorMaxLines: 1,
        ),
        onChanged: (v) {
          onQty?.call(i, double.tryParse(v) ?? 0);
        },
      ),
    );
  }
}
