// What the table's cart shows: what reached the kitchen apart from what did not,
// with the cart itself untouched.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/line_config.dart';
import 'package:picpos_erp/domain/models/order_cart_rows.dart';

CartItemEntity _item(int id, double quantity,
        {double price = 2.5, String? note}) =>
    CartItemEntity(
      productId: id,
      productName: 'dish $id',
      productCode: 'D$id',
      quantity: quantity,
      unitPrice: price,
      note: note,
    );

String _show(OrderCartRow r) => '${r.kind.name} ${r.productId} x${r.quantity} '
    '= ${r.total} [${r.state.name}] cart:${r.cartIndex} sent:${r.sentPart}';

void main() {
  test('an item sent and then ordered again is two rows of one cart line', () {
    final rows = orderCartRows(
      items: [_item(1, 4), _item(2, 1)],
      sent: {kitchenLineKey(1): 3},
      states: {kitchenLineKey(1): KitchenLineState.preparing},
    );
    expect(rows.map(_show), [
      'sent 1 x3.0 = 7.5 [preparing] cart:0 sent:3.0',
      'fresh 1 x1.0 = 2.5 [fresh] cart:0 sent:3.0',
      'fresh 2 x1.0 = 2.5 [fresh] cart:1 sent:0.0',
    ]);
  });

  test('the two parts add up to the cart line to the last fils', () {
    final item = _item(1, 3, price: 0.335);
    final rows = orderCartRows(items: [item], sent: {kitchenLineKey(1): 1});
    expect(rows, hasLength(2));
    expect(rows[0].total + rows[1].total,
        moreOrLessEquals(item.totalBeforeTax, epsilon: 1e-9));
  });

  test('two cart lines of one item share what was sent, in order', () {
    expect(
      allocateSent([
        (key: kitchenLineKey(1), quantity: 2.0),
        (key: kitchenLineKey(1), quantity: 2.0),
        (key: kitchenLineKey(2), quantity: 1.0),
      ], {
        kitchenLineKey(1): 3,
      }),
      [2.0, 1.0, 0.0],
    );
  });

  test('reduced or removed after sending: a row that waits for its cancel '
      'ticket', () {
    final rows = orderCartRows(
      items: [_item(1, 1)],
      sent: {kitchenLineKey(1): 3, kitchenLineKey(2): 2},
      names: {1: 'dish 1', 2: 'dish 2'},
    );
    expect(rows.map((r) => (r.kind, r.productId, r.quantity)), [
      (OrderRowKind.sent, 1, 1.0),
      (OrderRowKind.cancelled, 1, 2.0),
      (OrderRowKind.cancelled, 2, 2.0),
    ]);
    expect(rows.last.name, 'dish 2');
    expect(rows.last.cartIndex, isNull);
  });

  test('two ways of one item: what was sent of one is not counted on the '
      'other', () {
    final rows = orderCartRows(
      items: [_item(1, 2, note: '+cheese'), _item(1, 1)],
      sent: {kitchenLineKey(1): 1, kitchenLineKey(1, 'زيادة — +cheese'): 1},
      states: {kitchenLineKey(1, '+cheese'): KitchenLineState.ready},
    );
    expect(rows.map((r) => (r.kind, r.quantity, r.note, r.state)), [
      (OrderRowKind.sent, 1.0, '+cheese', KitchenLineState.ready),
      (OrderRowKind.sent, 1.0, null, KitchenLineState.sent),
      (OrderRowKind.fresh, 1.0, '+cheese', KitchenLineState.fresh),
    ]);
  });

  test('nothing sent: every row is new', () {
    final rows = orderCartRows(items: [_item(1, 2)], sent: const {});
    expect(rows.single.kind, OrderRowKind.fresh);
    expect(rows.single.sentPart, 0);
  });
}
