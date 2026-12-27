// سطرٌ من سلّة الطاولة: مرسلٌ لا يُعدَّل إلا بإجراء، أو جديدٌ يُعدَّل ويُحذف
// وتُكتب ملاحظتُه، أو ملغىً ينتظر تذكرتَه.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/design_system/type_scale.dart';
import '../../../../domain/models/order_cart_rows.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../tables_picpos/widgets/restaurant_style.dart';

class TablePosCartItem extends StatelessWidget {
  const TablePosCartItem({
    super.key,
    required this.row,
    required this.stateKnown,
    required this.onUpdateQuantity,
    required this.onRemove,
    required this.onAddNote,
    required this.onCorrectSent,
  });

  final OrderCartRow row;

  /// هل قُرئت تذاكرُ المطبخ؟ قبلها لا تُقال حالٌ لا نعرفها.
  final bool stateKnown;

  /// الكمّيّةُ الجديدةُ لسطر السلّة كلِّه.
  final void Function(int index, double quantity) onUpdateQuantity;
  final void Function(int index) onRemove;
  final void Function(int index) onAddNote;
  final void Function(OrderCartRow row) onCorrectSent;

  bool get _fresh => row.kind == OrderRowKind.fresh;

  /// كمّيّةُ سطر السلّة بعد أن يصير الجديدُ منه [fresh].
  void _setFresh(double fresh) {
    final index = row.cartIndex!;
    final quantity = row.sentPart + fresh;
    if (quantity <= 1e-9) {
      onRemove(index);
    } else {
      onUpdateQuantity(index, quantity);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cancelled = row.kind == OrderRowKind.cancelled;
    final note = row.note?.trim() ?? '';
    return Container(
      key: Key('cart_row_${row.kind.name}_${row.productId}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w700,
                    color: context.picposText,
                    decoration:
                        cancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (stateKnown)
                  Text(
                    cancelled
                        ? tr('ملغى · بانتظار إرسال التصحيح')
                        : _fresh
                            ? '● ${kitchenStateLabel(row.state)}'
                            : '✓ ${kitchenStateLabel(row.state)}',
                    style: TextStyle(
                      fontSize: FontScale.micro,
                      color: cancelled
                          ? context.restaurantRedInk
                          : kitchenStateInk(context, row.state),
                    ),
                  ),
                if (note.isNotEmpty && _fresh)
                  Text(
                    note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.micro,
                        color: context.restaurantAmberInk),
                  ),
                if (_fresh)
                  Row(children: [
                    _link(context, tr('ملاحظة'), const Key('cart_row_note'),
                        () => onAddNote(row.cartIndex!)),
                    const SizedBox(width: 10),
                    _link(context, tr('حذف'), const Key('cart_row_delete'),
                        () => _setFresh(0),
                        color: context.restaurantRedInk),
                  ]),
                if (row.kind == OrderRowKind.sent)
                  _link(context, tr('تعديل المرسل'),
                      const Key('cart_row_correct'), () => onCorrectSent(row)),
              ],
            ),
          ),
          _quantity(context),
          SizedBox(
            width: 92,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: cancelled
                  ? const SizedBox.shrink()
                  : MoneyText(row.total),
            ),
          ),
        ],
      ),
    );
  }

  Widget _link(
          BuildContext context, String label, Key key, VoidCallback onTap,
          {Color? color}) =>
      InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: FontScale.caption,
              fontWeight: FontWeight.w700,
              color: color ?? context.restaurantBlueInk,
            ),
          ),
        ),
      );

  Widget _quantity(BuildContext context) => SizedBox(
        width: 104,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _step(context, PhosphorIconsBold.plus, const Key('cart_row_plus'),
                _fresh ? () => _setFresh(row.quantity + 1) : null),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${row.kind == OrderRowKind.cancelled ? '−' : ''}'
                  '${quantityText(row.quantity)}',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: FontScale.body,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            _step(context, PhosphorIconsBold.minus, const Key('cart_row_minus'),
                _fresh ? () => _setFresh(row.quantity - 1) : null),
          ],
        ),
      );

  Widget _step(
          BuildContext context, IconData icon, Key key, VoidCallback? onTap) =>
      Material(
        color: context.picposCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
              color: onTap == null
                  ? context.picposHairline
                  : context.picposMuted),
        ),
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(
              icon,
              size: IconScale.compact,
              color: onTap == null
                  ? context.picposMuted.withValues(alpha: 0.4)
                  : context.picposText,
            ),
          ),
        ),
      );
}
