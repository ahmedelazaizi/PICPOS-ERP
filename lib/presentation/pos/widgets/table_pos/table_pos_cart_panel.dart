// 11 — سلّةُ الطلب: رأسٌ بعدد السطور وما لم يُرسَل، والسطورُ تتمرّر وحدَها.
import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/design_system/spacing.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../domain/models/order_cart_rows.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../tables_picpos/widgets/restaurant_style.dart';
import 'table_pos_cart_item.dart';
import 'table_pos_summary.dart' show buildClearTableButton;

class TablePosCartPanel extends StatelessWidget {
  const TablePosCartPanel({
    super.key,
    required this.rows,
    required this.stateKnown,
    required this.onUpdateQuantity,
    required this.onRemove,
    required this.onAddNote,
    required this.onCorrectSent,
    required this.onClearFresh,
    required this.onClearTable,
  });

  final List<OrderCartRow> rows;
  final bool stateKnown;
  final void Function(int, double) onUpdateQuantity;
  final void Function(int) onRemove;
  final void Function(int) onAddNote;
  final void Function(OrderCartRow) onCorrectSent;
  final VoidCallback onClearFresh;

  /// إفراغُ الطاولة كلِّها — الفعلُ القائم بصلاحيّته.
  final VoidCallback onClearTable;

  @override
  Widget build(BuildContext context) {
    final fresh = rows.where((r) => r.kind == OrderRowKind.fresh).length;
    final lines = rows.where((r) => r.kind != OrderRowKind.cancelled).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('سلة الطلب'),
                      style: TextStyle(
                        fontSize: FontScale.title,
                        fontWeight: FontWeight.w800,
                        color: context.picposText,
                        height: 1.3,
                      ),
                    ),
                    Text(
                      stateKnown
                          ? tr('{p0} سطور · {p1} غير مرسلة',
                              {'p0': lines, 'p1': fresh})
                          : tr('{p0} سطور', {'p0': lines}),
                      key: const Key('cart_counts'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: FontScale.caption,
                          color: context.picposMuted),
                    ),
                  ],
                ),
              ),
              buildClearTableButton(
                  enabled: lines > 0, onPressed: onClearTable),
              const SizedBox(width: Spacing.xs),
              OutlinedButton(
                key: const Key('cart_clear_fresh'),
                onPressed: stateKnown && fresh > 0 ? onClearFresh : null,
                style: RestaurantButtons.danger(context, height: 34),
                child: Text(tr('إفراغ الجديد')),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: context.picposHairline),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    tr('السلة فارغة. اختر أصنافاً من القائمة.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.picposMuted),
                  ),
                )
              : ListView.builder(
                  key: const Key('cart_rows'),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: rows.length,
                  itemBuilder: (_, i) => TablePosCartItem(
                    row: rows[i],
                    stateKnown: stateKnown,
                    onUpdateQuantity: onUpdateQuantity,
                    onRemove: onRemove,
                    onAddNote: onAddNote,
                    onCorrectSent: onCorrectSent,
                  ),
                ),
        ),
        if (stateKnown && fresh > 0)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: context.restaurantAmberFill,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              tr('توجد أصناف جديدة لم تُرسل للمطبخ. الإرسال يخص الجديد فقط.'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: FontScale.micro,
                  color: context.restaurantAmberInk),
            ),
          ),
      ],
    );
  }
}
