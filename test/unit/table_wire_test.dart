// The tables wire contract: what one side serializes, the other side reads back.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

final _commands = <TableCommand>[
  OpenTableCommand(
      idempotencyKey: 'k', tableGid: 't', guestCount: 3, waiterUserId: 7),
  OpenTableCommand(
      idempotencyKey: 'k', tableGid: 't', guestCount: 1, onPaidTable: true),
  SetTableStatusCommand(
      idempotencyKey: 'k', tableGid: 't', status: 'out_of_service'),
  SubmitTableCartCommand(
    idempotencyKey: 'k',
    orderGid: 'o',
    base: const {5: 2},
    lines: const [
      TableCartLine(
          productId: 5,
          productGid: 'p',
          productName: 'x',
          quantity: 3,
          unitPrice: 1.5,
          taxRate: 16,
          note: 'n'),
    ],
    baseLines: const [
      TableCartLine(
          productId: 5,
          productName: '',
          quantity: 2,
          unitPrice: 1.5,
          note: 'before'),
    ],
    sendToKitchen: true,
    orderType: 'table',
    orderNote: 'on',
  ),
  DiscardEmptyOrderCommand(idempotencyKey: 'k', orderGid: 'o'),
  SetOrderDiscountCommand(
      idempotencyKey: 'k', orderGid: 'o', type: 'percent', value: 10),
  SetOrderTaxCommand(idempotencyKey: 'k', orderGid: 'o', enabled: true),
  SetItemNotesCommand(
      idempotencyKey: 'k', orderGid: 'o', itemGid: 'i', notes: null),
  RequestBillCommand(idempotencyKey: 'k', orderGid: 'o'),
  TransferOrderCommand(idempotencyKey: 'k', orderGid: 'o', toTableGid: 't2'),
  TransferOrderCommand(
      idempotencyKey: 'k',
      orderGid: 'o',
      toTableGid: 't2',
      itemQuantities: const {'i': 1.5}),
  MergeOrdersCommand(
      idempotencyKey: 'k', orderGid: 'o', targetOrderGid: 'o2'),
  CancelOrderCommand(idempotencyKey: 'k', orderGid: 'o'),
  CancelOrderCommand(idempotencyKey: 'k', orderGid: 'o', reason: 'r'),
  SetGuestCountCommand(idempotencyKey: 'k', orderGid: 'o', guestCount: 6),
  SetOrderCustomerCommand(
      idempotencyKey: 'k', orderGid: 'o', customerName: 'أبو سامي'),
  SetOrderCustomerCommand(
      idempotencyKey: 'k', orderGid: 'o', customerGid: 'party'),
  SetOrderCustomerCommand(idempotencyKey: 'k', orderGid: 'o'),
  BookTableCommand(
      idempotencyKey: 'k',
      tableGid: 't',
      guestName: 'أحمد',
      guestCount: 4,
      startsAt: DateTime.utc(2026, 12, 29, 17),
      durationMin: 90,
      phone: '079',
      notes: 'n'),
  CancelBookingCommand(idempotencyKey: 'k', bookingGid: 'b', reason: 'r'),
  SeatBookingCommand(idempotencyKey: 'k', bookingGid: 'b'),
  NoShowBookingCommand(idempotencyKey: 'k', bookingGid: 'b'),  CloseOrderCommand(idempotencyKey: 'k', orderGid: 'o'),
  ReservePaymentCommand(idempotencyKey: 'k', orderGid: 'o', parts: const [
    TablePaymentPart(paymentGid: 'g1', amount: 4, splitLabel: 'ضيف 1'),
    TablePaymentPart(paymentGid: 'g2', amount: 6),
  ]),
  ReleasePaymentCommand(idempotencyKey: 'k', paymentGid: 'g', reason: 'r'),
  ConfirmPaymentCommand(
      idempotencyKey: 'k', paymentGid: 'g', invoiceGlobalId: 'inv'),
  ResolvePaymentCommand(idempotencyKey: 'k', paymentGid: 'g', reason: 'r'),
  ResolvePaymentCommand(
      idempotencyKey: 'k',
      paymentGid: 'g',
      reason: 'r',
      invoiceGlobalId: 'inv'),
  SetWorkOrderStatusCommand(
      idempotencyKey: 'k', workOrderGid: 'w', status: 'ready'),
  ReprintWorkOrderCommand(idempotencyKey: 'k', workOrderGid: 'w'),
];

Map<String, dynamic> _wire(Map<String, dynamic> body) =>
    jsonDecode(jsonEncode(body)) as Map<String, dynamic>;

void main() {
  test('every write operation has a command that parses back identically', () {
    expect(
      _commands.map((c) => c.op).toSet(),
      TableOp.values.toSet()..removeAll([TableOp.live, TableOp.paymentStatus]),
    );
    for (final command in _commands) {
      final parsed = TableCommand.parse(
        command.op,
        params: command.pathParams,
        body: _wire(command.toBody()),
        idempotencyKey: command.idempotencyKey,
      );
      expect(parsed.fingerprint, command.fingerprint, reason: command.op.name);
      expect(parsed.runtimeType, command.runtimeType);
      final path = command.op.path(command.pathParams);
      expect(path, startsWith(command.op.root.lan));
      expect(path, isNot(contains('<')));
    }
  });

  test('a command without a key or with a bad body is validation_failed', () {
    TableCommand parse(String? key, Map<String, dynamic> body) =>
        TableCommand.parse(TableOp.open,
            params: const {'tableGid': 't'}, body: body, idempotencyKey: key);
    final refused = throwsA(isA<TableApiException>().having(
        (e) => e.code, 'code', TableErrorCode.validationFailed));

    expect(() => parse(null, {'guestCount': 2}), refused);
    expect(() => parse('k', {'guestCount': 'two'}), refused);
  });

  test('an error survives the wire and is caught as a table rejection', () {
    for (final code in TableErrorCode.values.where((c) => c.status != 0)) {
      final sent = TableApiException(code, serverMessage: 'من الرئيسي');
      final read = TableApiException.fromResponse(
          code.status, jsonEncode(sent.toBody()));
      expect(read.code, code);
      expect(read, isA<TableTransitionException>());
    }
    expect(
      TableApiException.fromResponse(409,
              '{"code":"table_transition_rejected","message":"سبب الرئيسي"}')
          .message,
      'سبب الرئيسي',
    );
    final denied = TableApiException.fromResponse(
        403, '{"error":"User #2 lacks permission: tables_merge"}');
    expect(denied.code, TableErrorCode.permissionDenied);
    expect(denied.permission, 'tables_merge');
    expect(TableApiException.fromResponse(404, 'Route not found').code,
        TableErrorCode.hostTooOld);
  });

  test('results survive the wire', () {
    const payment = TablePaymentState(
        paymentGid: 'g',
        status: TablePaymentStatus.settled,
        orderGid: 'o',
        amount: 4,
        splitLabel: 's',
        invoiceId: 9,
        invoiceGlobalId: 'ig',
        invoiceNumber: 'INV-1');
    final held = TablePaymentState(
        paymentGid: 'g2',
        status: TablePaymentStatus.pending,
        orderGid: 'o',
        amount: 6,
        heldBy: 'أمين',
        heldAt: DateTime.utc(2026, 1, 2, 3, 4),
        unlinkedInvoiceGid: 'ig2',
        unlinkedInvoiceNumber: 'INV-2');
    final order = TableOrderView(
      gid: 'o',
      id: 1,
      tableGid: 't',
      status: 'open',
      guestCount: 2,
      subtotal: 10,
      discount: 1,
      tax: 1.44,
      total: 10.44,
      openedAt: DateTime.utc(2026, 1, 2, 3),
      items: const [
        TableItemView(
            gid: 'i',
            id: 1,
            productId: 5,
            productName: 'x',
            quantity: 1,
            unitPrice: 10,
            taxRate: 16,
            total: 10),
      ],
      payments: [payment, held],
      kitchenSent: const [KitchenSentQuantity(5, 1)],
    );
    const table = TableView(
        gid: 't', id: 1, name: 'T1', capacity: 4, status: 'occupied');
    final command = TableCommandResult(
      tables: const [table],
      orders: [order],
      orderGid: 'o',
      mergeDiscount: MergeDiscountPlan.none,
    );
    final cart = TableCartResult(order: order, tickets: const [
      KitchenTicketResult(
          workOrderGid: 'w',
          orderNumber: 'WO01-001',
          station: 'kitchen',
          printed: false,
          printError: 'offline'),
    ]);
    final snapshot = TableLiveSnapshot(
      serverTime: DateTime.utc(2026),
      sections: const [TableSectionView(gid: 's', id: 1, name: 'Hall')],
      tables: const [table],
      orders: [order],
    );
    final paid = TablePaymentResult(payments: const [payment], order: order);

    expect(TableCommandResult.fromJson(_wire(command.toJson())).toJson(),
        command.toJson());
    expect(TableCartResult.fromJson(_wire(cart.toJson())).toJson(),
        cart.toJson());
    expect(cart.allPrinted, isFalse);
    expect(TableLiveSnapshot.fromJson(_wire(snapshot.toJson())).toJson(),
        snapshot.toJson());
    expect(TablePaymentResult.fromJson(_wire(paid.toJson())).toJson(),
        paid.toJson());
  });
}
