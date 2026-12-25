// LAN-1: a voucher sent by a client device settles invoices on the host.
// The host is the real router over its own database; the client has a separate
// database and receives the host's rows through the production delta pull.
// Runs on SQLite (test/integration) and PostgreSQL.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/client_schema_gate.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/sync/strategies/commercial_paper_sync_strategy.dart';
import 'package:shelf/shelf.dart' as shelf;

import 'ar1_open_balance_scenarios.dart';
import 'pay1_voucher_flow.dart';

/// The same invoice and party on both devices.
typedef SharedInvoice = ({
  String gid,
  String number,
  OpenBalanceCase host,
  OpenBalanceCase client,
  String partyGid,
});

typedef Reply = ({int status, Map<String, dynamic> body});

/// Paid, open on the invoice, the party's card and its ledger account.
typedef Books = ({double paid, double open, double balance, double ledger});

class LanPair {
  LanPair(this.v, this.client) : _router = ApiHandler(v.db).buildRouter().call;

  final VoucherFlow v;
  final AppDatabase client;
  final Future<shelf.Response> Function(shelf.Request) _router;
  AppDatabase get host => v.db;

  /// Rows a device creates itself start here, so they never equal host ids.
  static const deviceIds = 1000000000;
  var _seq = 0;

  static Future<LanPair> create(AppDatabase host) async {
    final v = await VoucherFlow.create(host);
    final client = AppDatabase.forTesting();
    await client.syncDefaultAccounts();
    DeltaPullService.instance.initialize(client);
    return LanPair(v, client);
  }

  Future<Reply> send(String method, String path,
      {Object? body, int userId = 1}) async {
    final res = await _router(shelf.Request(
      method,
      Uri.parse('http://localhost$path'),
      body: body == null ? null : jsonEncode(body),
      headers: {
        if (body != null) 'content-type': 'application/json',
        ClientSchemaGate.headerName: '${client.schemaVersion}',
      },
      context: {ApiUserCtx.userIdKey: userId},
    ));
    final text = await res.readAsString();
    return (
      status: res.statusCode,
      body: jsonDecode(text) as Map<String, dynamic>
    );
  }

  Future<Map<String, dynamic>> accepted(String path, Object body) async {
    final r = await send('POST', path, body: body);
    expect(r.status, 200, reason: '$path: ${r.body}');
    return r.body;
  }

  /// What the device pulls, parents first (the order of the production list).
  Future<void> pull() async {
    for (final table in const [
      'fiscal_years',
      'cost_centers',
      'accounts',
      'roles',
      'currencies',
      'categories',
      'units',
      'safes',
      'accounting_periods',
      'branches',
      'warehouses',
      'users',
      'parties',
      'products',
      'sales_invoices',
      'purchase_invoices',
      'payments',
      'journal_entries',
      'safe_transactions',
      'commercial_papers',
      'payment_allocations',
    ]) {
      final r = await send('GET', '/api/sync/pull?table=$table&limit=5000');
      expect(r.status, 200, reason: '$table: ${r.body}');
      for (final row in r.body['rows'] as List) {
        await DeltaPullService.instance
            .upsertRowForTest(table, Map<String, dynamic>.from(row as Map));
      }
    }
  }

  /// An invoice of [units] × 100 on credit, made on either device.
  Future<SharedInvoice> invoice(
      {required bool supplier,
      required bool onClient,
      double units = 10}) async {
    final n = ++_seq;
    final name = 'lan1 ${supplier ? 'supplier' : 'customer'} $n';
    if (onClient) await _makeOnClient(supplier, n, name, units);
    final table = supplier ? 'purchase_invoices' : 'sales_invoices';
    final party = supplier ? 'supplier_id' : 'customer_id';
    late final int hostId;
    if (onClient) {
      hostId = await _idOf(host, table, 'lan1-inv-$n');
    } else {
      hostId = supplier
          ? (await v.buy(name, units: units)).invoiceId
          : (await v.f.sell(name)).invoiceId;
    }
    await pull();
    final row = (await host.customSelect(
            'SELECT i.global_id AS gid, i.invoice_number AS number, '
            'i.$party AS party, p.global_id AS party_gid '
            'FROM $table i JOIN parties p ON p.id = i.$party WHERE i.id = $hostId')
        .getSingle())
        .data;
    final gid = row['gid'] as String;
    OpenBalanceCase at(int partyId, int invoiceId) => (
          partyId: partyId,
          invoiceId: invoiceId,
          supplier: supplier,
          open: units * 100,
          card: units * 100,
        );
    final clientId = await _idOf(client, table, gid);
    final partyGid = row['party_gid'] as String;
    return (
      gid: gid,
      number: row['number'] as String,
      host: at(row['party'] as int, hostId),
      client: at(await _idOf(client, 'parties', partyGid), clientId),
      partyGid: partyGid,
    );
  }

  Future<int> _idOf(AppDatabase db, String table, String gid) async =>
      (await db.customSelect('SELECT id FROM $table WHERE global_id = ?',
              variables: [Variable<String>(gid)]).getSingle())
          .data['id'] as int;

  /// The device writes its own party and invoice, then the invoice reaches the
  /// host the way the POS / purchase screens send it.
  Future<void> _makeOnClient(
      bool supplier, int n, String name, double units) async {
    final id = deviceIds + n;
    final total = units * 100;
    await client.insertParty(PartiesCompanion.insert(
        id: Value(id),
        name: name,
        isCustomer: Value(!supplier),
        isSupplier: Value(supplier),
        globalId: Value('lan1-party-$n')));
    final product = (await host.getProductById(v.f.productId))!;
    final line = {
      'productId': product.id,
      'productGlobalId': product.globalId,
      'quantity': units,
      'total': total,
    };
    if (supplier) {
      await client.into(client.purchaseInvoices).insert(
          PurchaseInvoicesCompanion.insert(
              id: Value(id),
              invoiceNumber: 'DEV-P-$n',
              supplierId: id,
              warehouseId: 1,
              invoiceDate: DateTime.now(),
              subtotal: Value(total),
              total: Value(total),
              paid: const Value(0),
              status: const Value('pending'),
              globalId: Value('lan1-inv-$n')));
      await accepted('/api/purchases', {
        'globalId': 'lan1-inv-$n',
        'supplierId': id,
        'supplierGlobalId': 'lan1-party-$n',
        'supplierName': name,
        'warehouseId': v.f.warehouseId,
        'paid': 0,
        'paymentMethod': 'credit',
        'items': [
          {...line, 'unitCost': 100.0}
        ],
      });
    } else {
      await client.into(client.salesInvoices).insert(
          SalesInvoicesCompanion.insert(
              id: Value(id),
              invoiceNumber: 'DEV-S-$n',
              customerId: Value(id),
              warehouseId: 1,
              invoiceDate: DateTime.now(),
              userId: 1,
              subtotal: Value(total),
              total: Value(total),
              paid: const Value(0),
              status: const Value('pending'),
              globalId: Value('lan1-inv-$n')));
      await accepted('/api/sales', {
        'globalId': 'lan1-inv-$n',
        'customerId': id,
        'customerGlobalId': 'lan1-party-$n',
        'customerName': name,
        'warehouseId': v.f.warehouseId,
        'userId': 1,
        'subtotal': total,
        'total': total,
        'paid': 0,
        'paymentMethod': 'credit',
        'items': [
          {...line, 'unitPrice': 100.0}
        ],
      });
    }
  }

  /// The body a client device sends for a cash voucher of [amount].
  Map<String, dynamic> voucher(SharedInvoice i, String gid, double amount,
          {List<Map<String, dynamic>>? allocations}) =>
      {
        'kind': i.host.supplier ? 'payment' : 'receipt',
        'mode': 'standard',
        'globalId': gid,
        'amount': amount,
        'category': i.host.supplier ? 'supplier_payment' : 'customer_payment',
        'description': 'lan1',
        'partyId': i.client.partyId,
        'partyGlobalId': i.partyGid,
        'safeId': v.f.safeId,
        'allocations': ?allocations,
      };

  Map<String, dynamic> on(SharedInvoice i, double amount) => {
        'invoiceType': i.host.supplier ? 'purchase' : 'sales',
        'invoiceGlobalId': i.gid,
        // The device's own row id: the host must not read anything into it.
        'invoiceId': i.client.invoiceId,
        'invoiceNumber': i.number,
        'amount': amount,
      };

  static String full(bool supplier) =>
      '/api/vouchers/${supplier ? 'payment' : 'receipt'}';
  static String dialog(bool supplier) =>
      supplier ? '/api/expenses' : '/api/receipts';

  Future<Books> books(AppDatabase db, OpenBalanceCase c) async {
    final table = c.supplier ? 'purchase_invoices' : 'sales_invoices';
    final paid = (await db
            .customSelect('SELECT paid FROM $table WHERE id = ${c.invoiceId}')
            .getSingle())
        .data['paid'] as num;
    final net = (await db.customSelect(
                'SELECT COALESCE(SUM(l.debit - l.credit), 0) AS net '
                'FROM journal_entry_lines l '
                'JOIN journal_entries e ON e.id = l.entry_id '
                'JOIN parties p ON p.account_id = l.account_id '
                'WHERE p.id = ${c.partyId} AND e.is_deleted = ${db.sqlBool(false)}')
            .getSingle())
        .data['net'] as num;
    return (
      paid: paid.toDouble(),
      open: await db.getInvoiceOpenRemaining(c.invoiceId, supplier: c.supplier),
      balance: (await db.getPartyById(c.partyId))!.balance,
      ledger: c.supplier ? -net.toDouble() : net.toDouble(),
    );
  }

  /// Both devices, after a pull, say the same thing.
  Future<void> expectBooks(SharedInvoice i, Books want, String step) async {
    expect(await books(host, i.host), want, reason: '$step: host');
    await pull();
    expect(await books(client, i.client), want, reason: '$step: client');
    final rows = await client.getPartyStatement(i.client.partyId);
    expect(rows.last.balance.abs(), want.balance.abs(),
        reason: '$step: account statement on the client');
  }

  Future<({int vouchers, int payments, int allocations})> written() async => (
        vouchers: (await host.select(host.safeTransactions).get()).length,
        payments: (await host.select(host.payments).get()).length,
        allocations: (await host.select(host.paymentAllocations).get()).length,
      );

  Future<String> note(String gid) async =>
      (await (host.select(host.safeTransactions)
                ..where((t) => t.globalId.equals(gid)))
              .getSingle())
          .description ??
      '';
}

Books settled(double paid, {double total = 1000, double excess = 0}) => (
      paid: paid,
      open: total - paid,
      balance: total - paid - excess,
      ledger: total - paid - excess,
    );

void hostAllocationTests(Future<AppDatabase> Function() open) {
  late LanPair p;
  setUpAll(() async => p = await LanPair.create(await open()));
  tearDownAll(() async {
    p.v.f.container.dispose();
    await p.client.close();
  });

  for (final supplier in [false, true]) {
    final side = supplier ? 'supplier' : 'customer';

    for (final onClient in [false, true]) {
      final origin = onClient ? 'client' : 'host';

      test('$side, invoice made on the $origin: part, rest, then excess',
          () async {
        final i = await p.invoice(supplier: supplier, onClient: onClient);
        if (onClient) {
          expect(i.client.invoiceId, isNot(i.host.invoiceId));
        } else {
          expect(i.client.invoiceId, i.host.invoiceId);
        }
        final id = 'lan1-$side-$origin';
        final part = await p.accepted(LanPair.full(supplier),
            p.voucher(i, '$id-1', 400, allocations: [p.on(i, 400)]));
        expect(part['allocation'], containsPair('applied', 400));
        expect(part['allocation'], containsPair('skipped', isEmpty));
        await p.expectBooks(i, settled(400), 'part');

        await p.accepted(LanPair.dialog(supplier),
            p.voucher(i, '$id-2', 600, allocations: [p.on(i, 600)]));
        await p.expectBooks(i, settled(1000), 'rest, sent by the dialog');

        final j = await p.invoice(supplier: supplier, onClient: onClient);
        final over = await p.accepted(LanPair.full(supplier),
            p.voucher(j, '$id-3', 1300, allocations: [p.on(j, 1000)]));
        expect(over['allocation'], containsPair('onAccount', 300));
        await p.expectBooks(j, settled(1000, excess: 300), 'excess');
      });
    }

    test('$side: a voucher sent again changes nothing', () async {
      for (final path in [LanPair.full(supplier), LanPair.dialog(supplier)]) {
        final i = await p.invoice(supplier: supplier, onClient: true);
        final body = p.voucher(i, 'lan1-again-${i.gid}', 400,
            allocations: [p.on(i, 400)]);
        final first = await p.accepted(path, body);
        final before = await p.written();
        final again = await p.accepted(path, body);
        expect(again['duplicate'], isTrue);
        expect(again['serverId'], first['serverId']);
        expect(again['allocation'], containsPair('applied', 400));
        expect(await p.written(), before);
        await p.expectBooks(i, settled(400), path);
      }
    });

    test('$side: settled elsewhere first, the money still goes on account',
        () async {
      final i = await p.invoice(supplier: supplier, onClient: true);
      final late =
          p.voucher(i, 'lan1-late-$side', 1000, allocations: [p.on(i, 1000)]);
      await p.accepted(LanPair.full(supplier),
          p.voucher(i, 'lan1-first-$side', 700, allocations: [p.on(i, 700)]));
      final r = await p.accepted(LanPair.full(supplier), late);
      final a = r['allocation'] as Map<String, dynamic>;
      expect((a['requested'], a['applied'], a['onAccount']), (1000, 300, 700));
      expect(((a['skipped'] as List).single as Map)['invoiceNumber'], i.number);
      expect(await p.note('lan1-late-$side'), contains(i.number),
          reason: 'the voucher itself says what was not allocated');
      await p.expectBooks(i, settled(1000, excess: 700), 'late voucher');

      final none = await p.accepted(LanPair.dialog(supplier),
          p.voucher(i, 'lan1-none-$side', 50, allocations: [p.on(i, 50)]));
      expect(none['allocation'], containsPair('applied', 0));
      await p.expectBooks(i, settled(1000, excess: 750), 'nothing left');
    });

    test('$side: the host settles only an open invoice of the same party',
        () async {
      final i = await p.invoice(supplier: supplier, onClient: false);
      final other = await p.invoice(supplier: supplier, onClient: false);
      final voided = await p.invoice(supplier: supplier, onClient: false);
      final returned = await p.invoice(supplier: supplier, onClient: false);
      final party = supplier ? 'supplier_id' : 'customer_id';
      final table = supplier ? 'purchase_invoices' : 'sales_invoices';
      for (final (invoice, status) in [
        (voided, 'voided'),
        (returned, 'returned')
      ]) {
        await p.host.customStatement(
            "UPDATE $table SET $party = ${i.host.partyId}, status = '$status' "
            'WHERE id = ${invoice.host.invoiceId}');
      }
      final wrongKind = {
        ...p.on(i, 10),
        'invoiceType': supplier ? 'sales' : 'purchase'
      };
      final r = await p.accepted(
          LanPair.full(supplier),
          p.voucher(i, 'lan1-guard-$side', 900, allocations: [
            p.on(other, 100),
            p.on(voided, 100),
            p.on(returned, 100),
            {...p.on(i, 100), 'invoiceGlobalId': 'no-such-invoice'},
            // The device's row id alone never finds an invoice.
            {...p.on(i, 100)}..remove('invoiceGlobalId'),
            wrongKind,
            p.on(i, -50),
            p.on(i, 200),
          ]));
      expect(r['allocation'], containsPair('applied', 200));
      expect((r['allocation'] as Map)['skipped'], hasLength(7));
      expect((await p.books(p.host, other.host)).paid, 0);
      final b = await p.books(p.host, i.host);
      expect((b.paid, b.open, b.balance), (200, 800, 100));
    });

    test('$side: twice the same invoice, and more than the voucher', () async {
      final i = await p.invoice(supplier: supplier, onClient: false);
      await p.accepted(
          LanPair.full(supplier),
          p.voucher(i, 'lan1-twice-$side', 500,
              allocations: [p.on(i, 400), p.on(i, 400)]));
      await p.expectBooks(i, settled(500), 'capped at the voucher');
    });

    test('$side: the discount and the currency are recorded with the voucher',
        () async {
      final code = supplier ? 'QAS' : 'QAC';
      final currencyId = await p.host.into(p.host.currencies).insert(
          CurrenciesCompanion.insert(code: code, name: code, symbol: code));
      for (final path in [LanPair.dialog(supplier), LanPair.full(supplier)]) {
        final i = await p.invoice(supplier: supplier, onClient: true);
        final gid = 'lan1-discount-${i.gid}';
        await p.accepted(path, {
          ...p.voucher(i, gid, 750, allocations: [p.on(i, 750)]),
          'discount': 50,
          // The device's own row id of the currency; its code is shared.
          'currencyId': 999999,
          'currencyCode': code,
          'exchangeRate': 2,
          'foreignAmount': 375,
        });
        await p.expectBooks(
            i, (paid: 750, open: 250, balance: 200, ledger: 200), path);
        final row = await (p.host.select(p.host.safeTransactions)
              ..where((t) => t.globalId.equals(gid)))
            .getSingle();
        expect((row.discount, row.exchangeRate, row.foreignAmount),
            (50, 2, 375));
        expect(row.currencyId, currencyId);
      }
      // A currency the host does not have never costs the voucher.
      final j = await p.invoice(supplier: supplier, onClient: true);
      await p.accepted(LanPair.dialog(supplier), {
        ...p.voucher(j, 'lan1-currency-$side', 100),
        'currencyId': 999999,
        'currencyCode': 'QQQ',
      });
    });

    test('$side: without the permission nothing is written', () async {
      final i = await p.invoice(supplier: supplier, onClient: false);
      final before = await p.written();
      for (final path in [LanPair.full(supplier), LanPair.dialog(supplier)]) {
        final r = await p.send('POST', path,
            body: p.voucher(i, 'lan1-denied-$side', 400,
                allocations: [p.on(i, 400)]),
            userId: p.v.f.userId);
        expect(r.status, 403, reason: '$path: ${r.body}');
      }
      expect(await p.written(), before);
      await p.expectBooks(i, settled(0), 'denied');
    });

    test('$side: an older client that sends no allocation works as before',
        () async {
      final i = await p.invoice(supplier: supplier, onClient: false);
      final before = await p.written();
      final r = await p.accepted(
          LanPair.full(supplier), p.voucher(i, 'lan1-old-$side', 400));
      expect(r.keys, unorderedEquals(['success', 'serverId']));
      expect((await p.written()).payments, before.payments);
      final b = await p.books(p.host, i.host);
      expect((b.paid, b.open, b.balance, b.ledger), (0, 1000, 600, 600));
      expect(await p.note('lan1-old-$side'), 'lan1');
    });
  }

  test('received cheques in one request: a returned cheque reopens its share',
      () async {
    final i = await p.invoice(supplier: false, onClient: true);
    final due = DateTime.now().add(const Duration(days: 30)).toIso8601String();
    Map<String, dynamic> cheque(int n, double amount) => {
          'paperNumber': 'LAN1-$n',
          'amount': amount,
          'dueDate': due,
          'issueDate': DateTime.now().toIso8601String(),
          'globalId': 'lan1-paper-$n',
          'partyId': i.client.partyId,
          'partyGlobalId': i.partyGid,
        };
    final body = {
      ...p.voucher(i, 'lan1-cheques', 800, allocations: [p.on(i, 800)]),
      'cheques': [cheque(1, 300), cheque(2, 500)],
    };
    await p.accepted('/api/vouchers/cheque-receipt', body);
    await p.expectBooks(i, settled(800), 'two cheques');
    final before = await p.written();
    final again = await p.accepted('/api/vouchers/cheque-receipt', body);
    expect(again['duplicate'], isTrue);
    expect(again['allocation'], containsPair('applied', 800));
    expect(await p.written(), before);

    final second = await (p.host.select(p.host.commercialPapers)
          ..where((c) => c.globalId.equals('lan1-paper-2')))
        .getSingle();
    await p.v.cheque(second.id, 'bounced');
    await p.expectBooks(i, settled(300), 'the second one returned');
    final lines = await p.client.getPartyStatement(i.client.partyId);
    expect([for (final l in lines) (l.debit, l.credit)],
        unorderedEquals([(1000, 0), (0, 300), (0, 500), (500, 0)]),
        reason: 'the return is a line of its own, once however often pulled');

    // A device that pulled the cheque before its history travelled with it.
    await p.client.delete(p.client.paperStatusHistory).go();
    final papers = await p.send('GET', '/api/commercial-papers');
    await CommercialPaperSyncStrategy(p.client).syncFromJson(papers.body);
    expect((await p.client.getPartyStatement(i.client.partyId)).last.balance, 700,
        reason: 'a full sync heals it');
  });

  test('a cheque settles its invoice to the last minor unit', () async {
    final i = await p.invoice(supplier: false, onClient: true, units: 1.00124);
    final now = DateTime.now().toIso8601String();
    final r = await p.accepted('/api/vouchers/cheque-receipt', {
      ...p.voucher(i, 'lan2-fils', 100.124, allocations: [p.on(i, 100.124)]),
      'cheques': [
        {
          'paperNumber': 'LAN2-FILS',
          'amount': 100.124,
          'dueDate': now,
          'issueDate': now,
          'globalId': 'lan2-fils-paper',
          'partyId': i.client.partyId,
          'partyGlobalId': i.partyGid,
        },
      ],
    });
    expect(r['allocation'], containsPair('applied', 100.124));
    expect(r['allocation'], containsPair('skipped', isEmpty));
    final b = await p.books(p.host, i.host);
    expect((b.open, b.balance), (0, 0));
  });

  test('a cheque of another party is refused with the whole voucher', () async {
    final i = await p.invoice(supplier: false, onClient: false);
    final other = await p.invoice(supplier: false, onClient: false);
    final before = await p.written();
    final now = DateTime.now().toIso8601String();
    final r = await p.send('POST', '/api/vouchers/cheque-receipt', body: {
      ...p.voucher(i, 'lan2-party', 100, allocations: [p.on(i, 100)]),
      'cheques': [
        {
          'paperNumber': 'LAN2-OTHER',
          'amount': 100,
          'dueDate': now,
          'issueDate': now,
          'globalId': 'lan2-other-paper',
          'partyId': other.client.partyId,
          'partyGlobalId': other.partyGid,
        },
      ],
    });
    expect(r.status, 422, reason: '${r.body}');
    expect(await p.written(), before);
  });

  test('two devices at the same moment settle no more than the invoice owes',
      () async {
    for (final supplier in [false, true]) {
      final i = await p.invoice(supplier: supplier, onClient: true);
      final replies = await Future.wait([
        for (final n in [1, 2])
          p.accepted(
              LanPair.full(supplier),
              p.voucher(i, 'lan2-together-$supplier-$n', 700,
                  allocations: [p.on(i, 700)])),
      ]);
      expect([for (final r in replies) (r['allocation'] as Map)['applied']],
          unorderedEquals([700, 300]));
      await p.expectBooks(i, settled(1000, excess: 400), 'together');
    }
  });

  group('the safe a payment dialog names', () {
    late SharedInvoice i;
    late int clerk, foreignBranch;
    var n = 0;

    /// A user who may record a quick expense and nothing else, in no branch.
    setUpAll(() async {
      i = await p.invoice(supplier: true, onClient: false);
      final role = await p.host
          .into(p.host.roles)
          .insert(RolesCompanion.insert(name: 'lan2 مصروف سريع'));
      final perm = await (p.host.select(p.host.permissions)
            ..where((x) => x.code.equals(PermissionCodes.posExpense)))
          .getSingle();
      await p.host.addPermissionToRole(role, perm.id);
      clerk = await p.host.createUser(
          username: 'lan2_clerk',
          password: 'lan2-pw-1',
          displayName: 'lan2',
          roleId: role);
      foreignBranch = await p.host.into(p.host.branches).insert(
          BranchesCompanion.insert(name: 'lan2 فرع آخر'));
    });

    Future<Safe> safe(String type, {bool active = true, int? branch}) async {
      final id = await p.host.into(p.host.safes).insert(SafesCompanion.insert(
          name: 'lan2 ${++n}',
          safeType: Value(type),
          balance: const Value(1000),
          isActive: Value(active),
          branchId: Value(branch),
          globalId: Value('lan2-safe-$n')));
      return (await p.host.getSafeById(id))!;
    }

    Future<Reply> pay(String? safeGid, {int userId = 1, bool allocate = false}) =>
        p.send('POST', '/api/expenses',
            userId: userId,
            body: {
              ...p.voucher(i, 'lan2-safe-voucher-${++n}', 100,
                  allocations: allocate ? [p.on(i, 100)] : null),
              'dialog': true,
              'safeGlobalId': safeGid,
            });

    test('that one is charged, a bank too, by who may write payments', () async {
      final bank = await safe('bank');
      expect((await pay(bank.globalId)).status, 200);
      expect((await p.host.getSafeById(bank.id))!.balance, 900);
      final before = await p.written();
      expect((await pay(bank.globalId, userId: clerk)).status, 403,
          reason: 'a quick expense never leaves the cash drawer');
      expect(
          (await pay((await safe('cash')).globalId,
                  userId: clerk, allocate: true))
              .status,
          403,
          reason: 'settling a supplier is a payment voucher');
      expect(await p.written(), before);
      expect(
          (await pay((await safe('cash')).globalId, userId: clerk)).status, 200);
    });

    test('or the voucher is refused: no other safe pays instead', () async {
      final elsewhere = await safe('cash', branch: foreignBranch);
      final stopped = await safe('cash', active: false);
      final before = await p.written();
      final drawer = (await p.host.getSafeById(p.v.f.safeId))!.balance;
      for (final (gid, user) in [
        ('no-such-safe', 1),
        (stopped.globalId, 1),
        (elsewhere.globalId, clerk),
      ]) {
        // 422, never 409: the outbox takes 409 for "already there".
        final r = await pay(gid, userId: user);
        expect(r.status, 422, reason: '$gid: ${r.body}');
        expect(r.body['error'], isA<String>());
      }
      expect(await p.written(), before);
      expect((await p.host.getSafeById(p.v.f.safeId))!.balance, drawer);
      expect((await pay(elsewhere.globalId)).status, 200,
          reason: 'the owner works in every branch');
    });
  });

  test('an issued cheque settles purchase invoices with its paper', () async {
    final i = await p.invoice(supplier: true, onClient: true);
    final body = {
      'paperNumber': 'LAN1-OUT',
      'type': 'cheque',
      'direction': 'issued',
      'partyId': i.client.partyId,
      'partyGlobalId': i.partyGid,
      'amount': 600.0,
      'issueDate': DateTime.now().toIso8601String(),
      'dueDate':
          DateTime.now().add(const Duration(days: 30)).toIso8601String(),
      'globalId': 'lan1-paper-out',
      'allocations': [p.on(i, 600)],
    };
    await p.accepted('/api/commercial-papers', body);
    await p.accepted('/api/commercial-papers', body);
    await p.expectBooks(i, settled(600), 'issued cheque, sent twice');
    final paper = await (p.host.select(p.host.commercialPapers)
          ..where((c) => c.globalId.equals('lan1-paper-out')))
        .getSingle();
    await p.v.cheque(paper.id, 'bounced');
    await p.expectBooks(i, settled(0), 'returned');
  });

  test('a cheque registered earlier settles once, however often it is used',
      () async {
    final i = await p.invoice(supplier: true, onClient: false);
    final paperId = await p.host.createCommercialPaper(
        paperNumber: 'LAN1-SAVED',
        type: 'cheque',
        direction: 'issued',
        partyId: i.host.partyId,
        amount: 400,
        issueDate: DateTime.now(),
        dueDate: DateTime.now().add(const Duration(days: 30)),
        globalId: 'lan1-paper-saved');
    final status = (await (p.host.select(p.host.commercialPapers)
              ..where((c) => c.id.equals(paperId)))
            .getSingle())
        .status;
    for (var n = 0; n < 2; n++) {
      final r = await p.send('PUT', '/api/commercial-papers/999999/status',
          body: {
            'status': status,
            'globalId': 'lan1-paper-saved',
            'changedBy': 1,
            'notes': 'used in a voucher',
            'allocations': [p.on(i, 400)],
          });
      expect(r.status, 200, reason: '${r.body}');
      expect(r.body['allocation'], containsPair('applied', 400));
    }
    await p.expectBooks(i, settled(400), 'saved cheque');

    final j = await p.invoice(supplier: true, onClient: false);
    final r = await p.send('PUT', '/api/commercial-papers/999999/status', body: {
      'status': status,
      'globalId': 'lan1-paper-saved',
      'changedBy': 1,
      'allocations': [p.on(j, 400)],
    });
    final a = r.body['allocation'] as Map;
    expect((a['requested'], a['applied'], a['onAccount']), (400, 0, 0));
    expect(((a['skipped'] as List).single as Map)['reason'], 'chequeUsed',
        reason: 'its money is already in the first invoice');
    expect((await p.books(p.host, j.host)).open, 1000);
  });

  test('a pulled allocation points at the invoice the device knows', () async {
    for (final supplier in [false, true]) {
      final i = await p.invoice(supplier: supplier, onClient: true);
      await p.accepted(
          LanPair.full(supplier),
          p.voucher(i, 'lan1-link-$supplier', 250,
              allocations: [p.on(i, 250)]));
      await p.pull();
      Future<double> onDevice() async => ((await p.client.customSelect(
                  'SELECT COALESCE(SUM(allocated_amount), 0) AS s '
                  'FROM payment_allocations WHERE invoice_type = ? '
                  'AND invoice_id = ?',
                  variables: [
                    Variable<String>(supplier ? 'purchase' : 'sales'),
                    Variable<int>(i.client.invoiceId),
                  ]).getSingle())
              .data['s'] as num)
          .toDouble();
      expect(await onDevice(), 250);

      // Rows an older version pulled still carry the host's invoice id.
      await p.client.customStatement(
          'UPDATE payment_allocations SET invoice_id = ${i.host.invoiceId} '
          'WHERE invoice_id = ${i.client.invoiceId}');
      await p.host.customStatement(
          "UPDATE ${supplier ? 'purchase_invoices' : 'sales_invoices'} "
          "SET notes = 'touched' WHERE id = ${i.host.invoiceId}");
      final r = await p.send('GET',
          '/api/sync/pull?limit=5000&table=${supplier ? 'purchase_invoices' : 'sales_invoices'}');
      for (final row in r.body['rows'] as List) {
        await DeltaPullService.instance.upsertRowForTest(
            supplier ? 'purchase_invoices' : 'sales_invoices',
            Map<String, dynamic>.from(row as Map));
      }
      expect(await onDevice(), 250, reason: 'healed with its invoice');
    }
  });
}
