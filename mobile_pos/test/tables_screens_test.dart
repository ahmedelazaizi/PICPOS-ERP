// d-10: the waiter's tables screens on the Cashier phone, driven through the
// shell against a stateful fake main. The phone never collects and never stores
// anything of the tables.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/shell/pos_shell.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

const _waiter = [
  'tables_view',
  'tables_pos_access',
  'tables_add_items',
  'tables_print_bill',
  'kitchen_manage',
];

/// The restaurant floor of the main: just enough of `/api/m1/tables/**`.
class _Floor extends FakeDesktop {
  _Floor({List<String> permissions = _waiter}) {
    policyExtra = {'permissions': permissions};
  }

  final status = {
    't1': 'occupied',
    't2': 'available',
    't3': 'paid',
    't4': 'out_of_service',
  };

  /// orderGid -> order. `items` is productId -> quantity.
  final orders = <String, Map<String, Object?>>{
    'o1': {
      'tableGid': 't1',
      'status': 'open',
      'items': <int, num>{11: 1},
      'sent': <int, num>{11: 1},
    },
  };
  bool offline = false;
  bool printerOk = true;

  /// `GET /api/settings` fails like a cut network while true.
  bool settingsDown = false;
  int settingsAsks = 0;

  /// Reads of the floor.
  int reads = 0;

  /// The next write is applied and its reply is lost.
  bool loseNextReply = false;
  final writes = <ApiRequest>[];
  final _done = <String, ApiResponse>{};
  int _orderNo = 1;
  final unprinted = <String>{};

  Map<String, Object?> bodyOf(String pathEnd) =>
      (writes.lastWhere((r) => r.path.endsWith(pathEnd)).body as Map).cast();
  List<ApiRequest> writesTo(String pathEnd) => [
    for (final r in writes)
      if (r.path.endsWith(pathEnd)) r,
  ];

  Map<String, Object?> _orderJson(String gid) {
    final order = orders[gid]!;
    final items = order['items'] as Map<int, num>;
    num price(int id) =>
        catalog.firstWhere((p) => p['id'] == id)['salePrice'] as num;
    String name(int id) =>
        '${catalog.firstWhere((p) => p['id'] == id)['name']}';
    final total = items.entries.fold<num>(
      0,
      (sum, e) => sum + price(e.key) * e.value,
    );
    return {
      'gid': gid,
      'tableGid': order['tableGid'],
      'status': order['status'],
      'guestCount': 2,
      'subtotal': total,
      'total': total,
      'items': [
        for (final e in items.entries)
          {
            'gid': '$gid-${e.key}',
            'productId': e.key,
            'productName': name(e.key),
            'quantity': e.value,
            'unitPrice': price(e.key),
            'total': price(e.key) * e.value,
          },
      ],
      'kitchenSent': [
        for (final e in (order['sent'] as Map<int, num>).entries)
          {'productId': e.key, 'quantity': e.value},
      ],
    };
  }

  List<Map<String, Object?>> get _tables => [
    for (final e in status.entries)
      {
        'gid': e.key,
        'sectionGid': e.key == 't4' ? 's2' : 's1',
        'name': e.key.toUpperCase(),
        'capacity': 4,
        'status': e.value,
        'isActive': true,
      },
  ];

  ApiResponse _ok(Object body) => ApiResponse(200, jsonEncode(body));

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (offline) throw ApiError.network('cut');
    if (request.path == '/api/settings') {
      settingsAsks++;
      if (settingsDown) throw ApiError.network('cut');
    }
    if (!request.path.startsWith('${M1TableRoutes.root}/')) {
      return super.send(request);
    }
    if (request.method == 'GET') {
      reads++;
      return _ok({
        'serverTime': '2026-11-08T14:00:00',
        'sections': [
          {'gid': 's1', 'name': 'Hall', 'sortOrder': 1},
          {'gid': 's2', 'name': 'Terrace', 'sortOrder': 2},
        ],
        'tables': _tables,
        'orders': [for (final gid in orders.keys) _orderJson(gid)],
      });
    }
    writes.add(request);
    final key = request.headers['x-idempotency-key']!;
    final reply = _done[key] ??= _apply(request);
    if (loseNextReply) {
      loseNextReply = false;
      throw ApiError.network('reply lost');
    }
    return reply;
  }

  ApiResponse _apply(ApiRequest request) {
    final body = (request.body as Map).cast<String, Object?>();
    final parts = request.path
        .substring(M1TableRoutes.root.length + 1)
        .split('/');
    if (parts.last == 'reprint') {
      final gid = parts[parts.length - 2];
      if (printerOk) unprinted.remove(gid);
      return _ok({
        'workOrderGid': gid,
        'orderNumber': 'WO-$gid',
        'station': 'bar',
        'printed': printerOk,
      });
    }
    if (parts.first != 'orders') {
      final table = parts.first;
      final gid = 'o${++_orderNo}';
      orders.removeWhere((_, o) => o['tableGid'] == table);
      orders[gid] = {
        'tableGid': table,
        'status': 'open',
        'items': <int, num>{},
        'sent': <int, num>{},
      };
      status[table] = 'occupied';
      return _ok({
        'orderGid': gid,
        'tables': _tables,
        'orders': [_orderJson(gid)],
      });
    }
    final gid = parts[1];
    final order = orders[gid]!;
    final table = order['tableGid'] as String;
    switch (parts.last) {
      case 'discard':
        orders.remove(gid);
        status[table] = 'available';
        return _ok({'tables': _tables, 'orders': []});
      case 'bill-request':
        order['status'] = 'bill_requested';
        return _ok({
          'tables': _tables,
          'orders': [_orderJson(gid)],
        });
    }
    final items = order['items'] as Map<int, num>;
    final base = {
      for (final row in body['base'] as List)
        (row as Map)['productId'] as int: row['quantity'] as num,
    };
    if (base.length != items.length ||
        items.entries.any((e) => base[e.key] != e.value)) {
      throw rejection(409, 'table_order_changed');
    }
    final wanted = <int, num>{};
    for (final line in (body['lines'] as List).cast<Map>()) {
      final id = line['productId'] as int;
      wanted[id] = (wanted[id] ?? 0) + (line['quantity'] as num);
    }
    items
      ..clear()
      ..addAll(wanted);
    final sent = order['sent'] as Map<int, num>;
    sent
      ..clear()
      ..addAll(wanted);
    final ticket = 'w${writes.length}';
    if (!printerOk) unprinted.add(ticket);
    return _ok({
      'order': _orderJson(gid),
      'tickets': [
        {
          'workOrderGid': ticket,
          'orderNumber': 'WO-$ticket',
          'station': 'bar',
          'printed': printerOk,
        },
      ],
    });
  }
}

late MemorySecretStore _secrets;
late PosHoldsStore _holds;

Future<void> _openShell(
  WidgetTester tester,
  FakeDesktop desktop, {
  Locale locale = const Locale('en'),
}) async {
  _secrets = MemorySecretStore();
  _holds = PosHoldsStore.memory();
  final session = PosSession(
    _secrets,
    clientFactory: (uri, fp, creds) => DeviceLanClient(
      transport: desktop,
      headers: const ApiHeaderBuilder(appVersion: 't'),
      kind: PosSession.kind,
      credentials: creds,
    ),
    holdsStoreFactory: (_) async => _holds,
  );
  await session.pair(
    PairingPayload(
      version: 2,
      kind: PairingKind.pos,
      url: Uri.parse('https://192.168.1.10:8443'),
      code: 'ABCD2345',
      fingerprint: 'ab12cd34' * 8,
      branchId: 3,
    ),
  );
  await session.login('waiter', 'pw');
  setSurface(tester, kPhone);
  await tester.pumpWidget(
    PicPosMaterialApp(
      settings: PicPosAppSettings(locale: locale),
      title: (_) => 'Test',
      home: PosShell(session: session, onOpenPairing: () {}),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _navLabel(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> _openTables(WidgetTester tester, FakeDesktop desktop) async {
  await _openShell(tester, desktop);
  await tester.tap(_navLabel('Tables'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _table(String gid) => find.byKey(ValueKey('tables.table.$gid'));

const _toBackground = [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];
const _toForeground = [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
];

Future<void> _lifecycle(
  WidgetTester tester,
  List<AppLifecycleState> states,
) async {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}
const _addItems = Key('tables.addItems');
const _send = Key('tables.send');
const _retry = Key('tables.retrySend');
const _reprint = Key('tables.reprint');
const _bill = Key('tables.billRequest');
const _back = Key('tables.back');
const _banner = Key('tables.banner');

bool _enabled(WidgetTester tester, Key key) =>
    tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed != null;

/// Opens the picker, taps each product (ids) and closes it.
Future<void> _pick(WidgetTester tester, List<int> ids) async {
  await _tap(tester, find.byKey(_addItems));
  for (final id in ids) {
    await _tap(tester, find.byKey(ValueKey('product-$id')));
  }
  await _tap(tester, find.byKey(const Key('tables.picker.done')));
}

Map<int, num> _quantities(List<Object?> rows) => {
  for (final row in rows.cast<Map>())
    row['productId'] as int: rows
        .cast<Map>()
        .where((r) => r['productId'] == row['productId'])
        .fold<num>(0, (sum, r) => sum + (r['quantity'] as num)),
};

void main() {
  setUpAll(loadTestFonts);

  group('the tab is offered', () {
    Future<bool> offered(WidgetTester tester, _Floor floor) async {
      await _openShell(tester, floor);
      return _navLabel('Tables').evaluate().isNotEmpty;
    }

    testWidgets('to a waiter of a restaurant', (tester) async {
      expect(await offered(tester, _Floor()), isTrue);
    });

    testWidgets('to a restaurant that only turned the tables flag on', (
      tester,
    ) async {
      final floor = _Floor()..hostSettings = {'feature.pos.tables': 'true'};
      expect(await offered(tester, floor), isTrue);
    });

    testWidgets('not by a main without tables_host_v1', (tester) async {
      expect(await offered(tester, _Floor()..hostHasTables = false), isFalse);
    });

    testWidgets('not without tables_view', (tester) async {
      expect(await offered(tester, _Floor(permissions: ['pos_sale'])), isFalse);
    });

    testWidgets('not when the business is not a restaurant', (tester) async {
      final floor = _Floor()
        ..hostSettings = {
          'industry_mode': 'supermarket',
          'feature.pos.tables': 'true',
        };
      expect(await offered(tester, floor), isFalse);
    });

    testWidgets('not when the main says nothing about restaurants', (
      tester,
    ) async {
      expect(await offered(tester, _Floor()..hostSettings = {}), isFalse);
    });
  });

  testWidgets('the floor shows sections, tables and their state', (
    tester,
  ) async {
    await _openTables(tester, _Floor());
    expect(find.text('Hall'), findsOneWidget);
    expect(find.text('Terrace'), findsOneWidget);
    for (final (gid, state) in [
      ('t1', 'Occupied'),
      ('t2', 'Available'),
      ('t3', 'Paid'),
      ('t4', 'Out of service'),
    ]) {
      expect(
        find.descendant(of: _table(gid), matching: find.text(state)),
        findsOneWidget,
        reason: gid,
      );
    }
    expect(
      find.descendant(of: _table('t1'), matching: find.text('100.00')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('open a table, add items, send them to the kitchen', (
    tester,
  ) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    await _tap(tester, _table('t2'));
    await _tap(tester, find.byKey(const Key('tables.guests.more')));
    await _tap(tester, find.byKey(const Key('tables.open.confirm')));
    expect(floor.bodyOf('t2/open'), {'guestCount': 3});

    expect(_enabled(tester, _send), isFalse, reason: 'nothing to send yet');
    await _pick(tester, [11, 11, 12]);
    expect(floor.writesTo('/cart'), isEmpty, reason: 'picking writes nothing');
    await _tap(tester, find.byKey(_send));

    final cart = floor.bodyOf('o2/cart');
    expect(cart['base'], isEmpty);
    expect(cart['sendToKitchen'], isTrue);
    expect(_quantities(cart['lines'] as List), {11: 2, 12: 1});
    expect(find.text('Sent to the kitchen'), findsOneWidget);
    expect(find.byKey(_reprint), findsNothing);
    expect(
      _enabled(tester, _send),
      isFalse,
      reason: 'everything reached the kitchen',
    );
  });

  testWidgets('adding to a running order keeps what it holds', (tester) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    await _tap(tester, _table('t1'));
    await _pick(tester, [11, 13]);
    await _tap(tester, find.byKey(_send));
    final cart = floor.bodyOf('o1/cart');
    expect(_quantities(cart['base'] as List), {11: 1});
    expect(_quantities(cart['lines'] as List), {11: 2, 13: 1});
  });

  testWidgets('a ticket that did not print is warned about and reprinted', (
    tester,
  ) async {
    final floor = _Floor()..printerOk = false;
    await _openTables(tester, floor);
    await _tap(tester, _table('t1'));
    await _pick(tester, [12]);
    await _tap(tester, find.byKey(_send));

    expect(find.text('The kitchen ticket was not printed'), findsOneWidget);
    expect(find.text('Sent to the kitchen'), findsNothing);
    await _tap(tester, find.byKey(_reprint));
    expect(find.byKey(_reprint), findsOneWidget, reason: 'still not printed');

    floor.printerOk = true;
    await _tap(tester, find.byKey(_reprint));
    expect(find.byKey(_reprint), findsNothing);
    expect(floor.unprinted, isEmpty);
    expect(find.text('Ticket printed'), findsOneWidget);
    expect(
      floor.writesTo('/cart'),
      hasLength(1),
      reason: 'a reprint sends no items',
    );
  });

  testWidgets('a closed warning stays on the order until the ticket prints', (
    tester,
  ) async {
    final floor = _Floor()..printerOk = false;
    await _openTables(tester, floor);
    await _tap(tester, _table('t1'));
    await _pick(tester, [12]);
    await _tap(tester, find.byKey(_send));
    await _tap(tester, find.byKey(const Key('tables.print.later')));
    await _tap(tester, find.byKey(_back));
    await _tap(tester, _table('t1'));
    floor.printerOk = true;
    await _tap(tester, find.byKey(const Key('tables.unprinted')));
    await _tap(tester, find.byKey(_reprint));
    expect(find.byKey(const Key('tables.unprinted')), findsNothing);
  });

  testWidgets('a cut network: a clear message, no action, nothing stored', (
    tester,
  ) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    await _tap(tester, _table('t1'));
    await _pick(tester, [12]);
    Future<List<String?>> stored() async => [
      for (final key in ['pos.sessionToken', 'pos.username', 'pos.branchId'])
        await _secrets.read(key),
    ];
    final before = await stored();

    floor.offline = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byKey(_banner), findsOneWidget);
    expect(
      find.textContaining(
        'No connection to the main computer. Table actions are stopped',
      ),
      findsOneWidget,
    );
    expect(_enabled(tester, _send), isFalse);
    expect(_enabled(tester, _addItems), isFalse);
    expect(floor.writes, isEmpty);
    expect(await stored(), before);
    expect(await _holds.allFor(5, 3), isEmpty);

    floor.offline = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byKey(_banner), findsNothing);
    expect(
      _enabled(tester, _send),
      isTrue,
      reason: 'the picked items are still there',
    );
  });

  testWidgets('a lost reply: the same command is sent again, nothing doubles', (
    tester,
  ) async {
    final floor = _Floor()..loseNextReply = true;
    await _openTables(tester, floor);
    await _tap(tester, _table('t1'));
    await _pick(tester, [12]);
    await _tap(tester, find.byKey(_send));

    expect(find.textContaining('not confirmed'), findsOneWidget);
    expect(find.text('Sent to the kitchen'), findsNothing);
    expect(
      _enabled(tester, _addItems),
      isFalse,
      reason: 'no editing while unanswered',
    );
    // The main did apply it, and the next poll shows that.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(_retry));

    final sends = floor.writesTo('o1/cart');
    expect(sends, hasLength(2));
    expect(
      sends[1].headers['x-idempotency-key'],
      sends[0].headers['x-idempotency-key'],
    );
    expect(floor.orders['o1']!['items'], {11: 1, 12: 1});
    expect(find.text('Sent to the kitchen'), findsOneWidget);
    expect(find.byKey(_retry), findsNothing);
  });

  testWidgets(
    'another device changed the order: Arabic message, picked items kept',
    (tester) async {
      final floor = _Floor();
      await _openShell(tester, floor, locale: const Locale('ar'));
      await _tap(tester, _navLabel('الطاولات'));
      await _tap(tester, _table('t1'));
      await _pick(tester, [12]);
      (floor.orders['o1']!['items'] as Map<int, num>)[13] = 1;
      await _tap(tester, find.byKey(_send));

      expect(find.textContaining('تغيّر الطلب من جهاز آخر'), findsOneWidget);
      expect(find.textContaining('server says'), findsNothing);
      expect(find.textContaining('table_order_changed'), findsNothing);
      // Sent again, on top of what the order holds now.
      await _tap(tester, find.byKey(_send));
      expect(floor.orders['o1']!['items'], {11: 1, 13: 1, 12: 1});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a change from another device appears by itself', (tester) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    floor.status['t2'] = 'reserved';
    expect(
      find.descendant(of: _table('t2'), matching: find.text('Reserved')),
      findsNothing,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _table('t2'), matching: find.text('Reserved')),
      findsOneWidget,
    );
  });

  testWidgets('the bill is requested, never collected', (tester) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    await _tap(tester, _table('t1'));
    await _tap(tester, find.byKey(_bill));
    expect(floor.writesTo('o1/bill-request'), hasLength(1));
    expect(find.text('Bill requested'), findsWidgets);
    expect(find.text('Pay'), findsNothing);
  });

  testWidgets('leaving a table just opened with no items frees it', (
    tester,
  ) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    await _tap(tester, _table('t2'));
    await _tap(tester, find.byKey(const Key('tables.open.confirm')));
    await _tap(tester, find.byKey(_back));
    expect(floor.writesTo('o2/discard'), hasLength(1));
    expect(floor.status['t2'], 'available');
  });

  testWidgets('leaving with unsent items asks first', (tester) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    await _tap(tester, _table('t1'));
    await _pick(tester, [12]);
    await _tap(tester, find.byKey(_back));
    expect(find.text('Unsent items will be discarded.'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    expect(find.byKey(_send), findsOneWidget);
    await _tap(tester, find.byKey(_back));
    await _tap(tester, find.byKey(const Key('tables.leave.confirm')));
    expect(_table('t1'), findsOneWidget);
    expect(floor.writes, isEmpty);
  });

  testWidgets('a paid table takes a new order, not more items', (tester) async {
    final floor = _Floor();
    await _openTables(tester, floor);
    floor.orders['o0'] = {
      'tableGid': 't3',
      'status': 'open',
      'items': <int, num>{11: 1},
      'sent': <int, num>{11: 1},
    };
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _tap(tester, _table('t3'));
    expect(_enabled(tester, _addItems), isFalse);
    await _tap(tester, find.byKey(const Key('tables.newOrder')));
    await _tap(tester, find.byKey(const Key('tables.open.confirm')));
    expect(floor.writesTo('t3/open-on-paid'), hasLength(1));
    expect(_enabled(tester, _addItems), isTrue);
  });

  testWidgets('a waiter without the add permission only reads', (tester) async {
    await _openTables(tester, _Floor(permissions: ['tables_view']));
    await _tap(tester, _table('t2'));
    expect(find.byKey(const Key('tables.open.confirm')), findsNothing);
    await _tap(tester, _table('t1'));
    expect(find.byKey(_addItems), findsNothing);
    expect(find.byKey(_send), findsNothing);
    expect(find.byKey(_bill), findsNothing);
  });

  testWidgets('a hidden tables screen stops asking the main', (tester) async {
    final floor = _Floor();
    await _openTables(tester, floor);

    await _tap(tester, _navLabel('Sale'));
    var before = floor.reads;
    await tester.pump(const Duration(seconds: 20));
    expect(floor.reads, before, reason: 'another tab is open');

    await _tap(tester, _navLabel('Tables'));
    expect(floor.reads, greaterThan(before), reason: 'read again when shown');

    await _lifecycle(tester, _toBackground);
    before = floor.reads;
    await tester.pump(const Duration(seconds: 20));
    expect(floor.reads, before, reason: 'the app is in the background');

    await _lifecycle(tester, _toForeground);
    expect(floor.reads, greaterThan(before));
  });

  testWidgets('an unanswered tables question waits for the app to return', (
    tester,
  ) async {
    final floor = _Floor()..settingsDown = true;
    await _openShell(tester, floor);
    expect(_navLabel('Tables'), findsNothing);

    await _lifecycle(tester, _toBackground);
    final before = floor.settingsAsks;
    await tester.pump(const Duration(minutes: 1));
    expect(floor.settingsAsks, before);

    floor.settingsDown = false;
    await _lifecycle(tester, _toForeground);
    expect(_navLabel('Tables'), findsOneWidget);
  });
}
