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

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: [
            DataColumn(label: Text(tr('الصنف'))),
            DataColumn(label: Text(tr('الدفعة / التشغيلة'))),
            DataColumn(label: Text(tr('المتاح بالمصدر')), numeric: true),
            DataColumn(label: Text(tr('الكمية المحولة'))),
            DataColumn(label: Text(tr('قيد الطريق')), numeric: true),
            DataColumn(label: Text(tr('المستلم')), numeric: true),
            if (editable) DataColumn(label: Text(tr('حذف'))),
          ],
          rows: [
            for (var i = 0; i < rows.length; i++)
              DataRow(cells: [
                DataCell(Text(rows[i].name, style: const TextStyle(fontWeight: FontWeight.bold))),
                DataCell(Text(rows[i].lot.isEmpty ? '—' : rows[i].lot)),
                DataCell(Text(rows[i].available == null ? '—' : _n(rows[i].available!))),
                DataCell(editable ? _qtyField(i) : Text(_n(rows[i].quantity))),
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

  Widget _qtyField(int i) {
    final r = rows[i];
    final over = r.available != null && r.quantity > r.available! + 1e-9;
    return SizedBox(
      width: 130,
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
