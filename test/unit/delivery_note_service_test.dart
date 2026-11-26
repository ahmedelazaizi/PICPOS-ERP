// P3-ج1 (schema 201 §2): إذن التسليم من الطرف إلى الطرف على قاعدة حقيقية
// (ScenarioWorld: مبيعات ومرتجعات بالمسار الحيّ) — الإصدار الكامل/الجزئي/الباقي،
// رفض التجاوز والفاتورة الملغاة والمرتجع، **المتبقي بعد مرتجع جزئي**، **التأكيد
// يعيد الفحص**، الإلغاء بسبب ثم إعادة الإصدار، رفض إلغاء المسلَّم والتأكيد
// المكرَّر، **ترقيم DO- تسلسلي تحت التزامن**، قاعدة «فاتورة لها إذن غير ملغى لا
// تُلغى ولا تُعدَّل حتى تحت open»، **ولا أثر مالي أو مخزني**، والحدود.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_original_link.dart';
import 'package:picpos_erp/services/delivery_note_service.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late DeliveryNoteService svc;
  late int prod;
  late int cust;

  setUp(() async {
    StockShortagePolicyService.resetCacheForTest();
    w = await ScenarioWorld.create();
    svc = DeliveryNoteService(w.db);
    prod = await w.addProduct('Q', price: 100, cost: 60, stock: 500);
    cust = await w.addCustomer('عميل التسليم');
  });
  tearDown(() async {
    StockShortagePolicyService.resetCacheForTest();
    await w.dispose();
  });

  /// فاتورة ببند واحد كميته [qty]؛ يعيد (معرّف الفاتورة، معرّف السطر).
  Future<(int, int)> invoice(double qty, {int? product}) async {
    final p = product ?? prod;
    final r = await w.sell([w.line(p, qty, 100)], customerId: cust);
    final id = r.invoiceId!;
    final items = await w.db.getSalesInvoiceItems(id);
    return (id, items.first.id);
  }

  Future<Map<String, dynamic>> issue(int inv, int item, double qty,
          {String? rid, String? notes}) =>
      svc.issue(
        userId: w.userId,
        invoiceId: inv,
        lines: [DeliveryIssueLine(item, qty)],
        clientRequestId: rid,
        notes: notes,
      );

  Future<void> expectRejected(
    Future<Object?> call,
    int status,
    String code,
  ) async {
    try {
      await call;
      fail('كان يجب الرفض $status/$code');
    } on DeliveryNoteException catch (e) {
      expect((e.status, e.code), (status, code), reason: e.message);
    }
  }

  /// المتبقي للسطر كما يراه العميل: المطلوب − المحسوب.
  Future<double> remainingOf(int inv, int item) async {
    final j = (await svc.loadInvoice(inv))!;
    final line = (j['lines'] as List).firstWhere((l) => l['invoiceItemId'] == item);
    final returned = (j['returnedBaseByProduct'] as Map)['${line['productId']}'];
    final ordered = (line['quantity'] as num).toDouble() -
        ((returned as num?)?.toDouble() ?? 0);
    var counted = 0.0;
    for (final e in j['priorEntries'] as List) {
      if (e['invoiceItemId'] == item && e['cancelled'] != true) {
        counted += (e['qty'] as num).toDouble();
      }
    }
    final v = ordered - counted;
    return v < 0 ? 0 : v;
  }

  test('001 إصدار كامل ثم جزئي ثم الباقي: المجموع لا يتجاوز كمية الفاتورة', () async {
    final (inv, item) = await invoice(10);
    final a = await issue(inv, item, 4);
    expect(a['noteNumber'], 'DO-0000001');
    final b = await issue(inv, item, 5);
    expect(b['noteNumber'], 'DO-0000002');
    expect(await remainingOf(inv, item), 1);
    await expectRejected(issue(inv, item, 2), 409, kDeliveryExceeds);
    final c = await issue(inv, item, 1);
    expect(c['noteNumber'], 'DO-0000003');
    expect(await remainingOf(inv, item), 0);
    await expectRejected(issue(inv, item, 1), 409, kDeliveryExceeds);
    final sum = await w.db.customSelect(
        'SELECT SUM(qty) AS s FROM delivery_note_items WHERE deleted_at IS NULL').getSingle();
    expect((sum.data['s'] as num).toDouble(), 10);
    // كلُّها «لم يتم»: حالتان فقط والإلغاء ليس حالة.
    final st = await w.db.customSelect(
        'SELECT DISTINCT status AS s FROM delivery_notes').get();
    expect(st.map((r) => r.data['s']).toList(), ['not_delivered']);
  });

  test('002 رفض التجاوز في إذنٍ واحد برسالة تذكر المتبقي', () async {
    final (inv, item) = await invoice(10);
    try {
      await issue(inv, item, 10.5);
      fail('كان يجب الرفض');
    } on DeliveryNoteException catch (e) {
      expect(e.code, kDeliveryExceeds);
      expect(e.message, contains('10'));
    }
    expect(await w.db.select(w.db.deliveryNotes).get(), isEmpty,
        reason: 'الرفض لا يترك صفاً ولا يحرق رقماً');
    expect((await issue(inv, item, 10))['noteNumber'], 'DO-0000001');
  });

  test('003 رفض إذن على فاتورة ملغاة وعلى مرتجع', () async {
    final (inv, item) = await invoice(10);
    await w.db.customStatement(
        "UPDATE sales_invoices SET status='voided' WHERE id=$inv");
    await expectRejected(issue(inv, item, 1), 409, kDeliveryInvoiceVoided);

    final (inv2, item2) = await invoice(10);
    await w.db.customStatement(
        "UPDATE sales_invoices SET sale_type='return' WHERE id=$inv2");
    await expectRejected(issue(inv2, item2, 1), 409, kDeliveryInvoiceReturn);

    final (inv3, item3) = await invoice(10);
    await w.db.customStatement(
        "UPDATE sales_invoices SET status='returned' WHERE id=$inv3");
    await expectRejected(issue(inv3, item3, 1), 409, kDeliveryInvoiceReturn);
  });

  test('004 المتبقي بعد مرتجع جزئي: فاتورة 10 ومرتجع 4 ⇒ 6؛ إذن مفتوح بـ6 ⇒ صفر',
      () async {
    final (inv, item) = await invoice(10);
    expect(await w.returnItems(inv, prod, 4), isTrue);
    await expectRejected(issue(inv, item, 7), 409, kDeliveryExceeds);
    expect(await remainingOf(inv, item), 6);
    final n = await issue(inv, item, 6);
    expect(n['noteNumber'], isNotEmpty);
    expect(await remainingOf(inv, item), 0,
        reason: 'المفتوح يحجز كميتَه فلا متبقيَ');
    await expectRejected(issue(inv, item, 1), 409, kDeliveryExceeds);
  });

  test('005 التأكيد يعيد الفحص: فاتورة 6 وإذن 6 ثم مرتجع 3 بعد الإصدار ⇒ يُرفض',
      () async {
    final (inv, item) = await invoice(6);
    final n = await issue(inv, item, 6);
    expect(await w.returnItems(inv, prod, 3), isTrue);
    await expectRejected(
        svc.confirm(userId: w.userId, noteId: n['id'] as int),
        409,
        kDeliveryExceeds);
    final row = await (w.db.select(w.db.deliveryNotes)
          ..where((x) => x.id.equals(n['id'] as int)))
        .getSingle();
    expect(row.status, 'not_delivered');
    // الحلُّ المنصوص: إلغاء الإذن ثم إعادة الإصدار بالكمية الصحيحة.
    await svc.cancel(userId: w.userId, noteId: n['id'] as int, reason: 'مرتجع');
    final again = await issue(inv, item, 3);
    await svc.confirm(userId: w.userId, noteId: again['id'] as int);
  });

  test('006 التأكيد لا يرفض إذناً لم يتجاوز الفعلي (فاتورة 10، إذن 6، مرتجع 3)',
      () async {
    final (inv, item) = await invoice(10);
    final n = await issue(inv, item, 6);
    expect(await w.returnItems(inv, prod, 3), isTrue);
    final r = await svc.confirm(userId: w.userId, noteId: n['id'] as int);
    expect(r['noteNumber'], n['noteNumber']);
    final row = await (w.db.select(w.db.deliveryNotes)
          ..where((x) => x.id.equals(n['id'] as int)))
        .getSingle();
    expect(row.status, 'delivered');
    expect(row.deliveredAt, isNotNull);
    expect(row.deliveredBy, w.userId);
  });

  test('007 إلغاء غير المسلَّم بسبب إلزامي ثم إعادة الإصدار ممكنة', () async {
    final (inv, item) = await invoice(10);
    final n = await issue(inv, item, 10);
    final id = n['id'] as int;
    await expectRejected(
        svc.cancel(userId: w.userId, noteId: id, reason: '   '),
        400,
        kDeliveryBadRequest);
    await expectRejected(issue(inv, item, 1), 409, kDeliveryExceeds);
    await svc.cancel(userId: w.userId, noteId: id, reason: 'خطأ كمية');
    final row = await (w.db.select(w.db.deliveryNotes)
          ..where((x) => x.id.equals(id)))
        .getSingle();
    expect(row.status, 'not_delivered', reason: 'الإلغاء ليس حالة ثالثة');
    expect(row.cancelledAt, isNotNull);
    expect(row.cancelledBy, w.userId);
    expect(row.cancelReason, 'خطأ كمية');
    await expectRejected(
        svc.cancel(userId: w.userId, noteId: id, reason: 'مرة ثانية'),
        409,
        kDeliveryAlreadyCancelled);
    final again = await issue(inv, item, 10);
    expect(again['noteNumber'], 'DO-0000002',
        reason: 'الرقمُ لا يُعاد بعد الإلغاء');
    await expectRejected(
        svc.confirm(userId: w.userId, noteId: id), 409, kDeliveryAlreadyCancelled);
  });

  test('008 رفض إلغاء المسلَّم ورفض التأكيد المكرر', () async {
    final (inv, item) = await invoice(10);
    final n = await issue(inv, item, 5);
    final id = n['id'] as int;
    await svc.confirm(userId: w.userId, noteId: id);
    await expectRejected(
        svc.confirm(userId: w.userId, noteId: id), 409, kDeliveryAlreadyConfirmed);
    await expectRejected(
        svc.cancel(userId: w.userId, noteId: id, reason: 'سبب'),
        409,
        kDeliveryDeliveredNoCancel);
    await expectRejected(
        svc.confirm(userId: w.userId, noteId: 99999), 404, kDeliveryNoNote);
  });

  test('009 ترقيم DO- تسلسلي بلا ثقوب ولا تكرار تحت طلبات متزامنة', () async {
    final invs = <(int, int)>[];
    for (var i = 0; i < 6; i++) {
      invs.add(await invoice(10));
    }
    final results = await Future.wait([
      for (final (inv, item) in invs) issue(inv, item, 3),
    ]);
    final numbers = results.map((r) => r['noteNumber'] as String).toList()..sort();
    expect(numbers, [for (var i = 1; i <= 6; i++) 'DO-${i.toString().padLeft(7, '0')}']);
    expect(numbers.toSet().length, 6);
    final stored = await w.db
        .customSelect('SELECT note_number AS n FROM delivery_notes ORDER BY n')
        .get();
    expect(stored.map((r) => r.data['n']).toList(), numbers);
  });

  test('010 تزامن على الفاتورة نفسها: المجموع لا يتجاوز الكمية', () async {
    final (inv, item) = await invoice(10);
    final outcomes = await Future.wait([
      for (var i = 0; i < 4; i++)
        issue(inv, item, 4).then<Object>((v) => v).catchError(
            (Object e) => e is DeliveryNoteException ? e : throw e),
    ]);
    final ok = outcomes.whereType<Map<String, dynamic>>().length;
    final rejected = outcomes.whereType<DeliveryNoteException>().length;
    expect(ok, 2, reason: '4+4 ≤ 10 ولا ثالثة');
    expect(rejected, 2);
    expect(await remainingOf(inv, item), 2);
  });

  test('011 فاتورة لها إذن غير ملغى لا تُلغى ولا تُعدَّل حتى تحت open؛ وبعد إلغاء الإذن تُلغى',
      () async {
    expect(await w.db.getSettingValue('invoice_edit_policy'), 'open');
    final (inv, item) = await invoice(10);
    final n = await issue(inv, item, 4);
    Future<void> expectBlocked(Future<void> Function() act) async {
      try {
        await act();
        fail('كان يجب المنع');
      } on SalesVoidBlockedException catch (e) {
        expect(e.message, contains('ألغِ إذن التسليم أولاً'));
      }
    }

    await expectBlocked(() => w.db.voidSalesInvoice(inv));
    await expectBlocked(() => w.db.deleteSalesInvoice(inv));
    await expectBlocked(() => w.db.updateSalesInvoice(
          invoiceId: inv,
          subtotal: 1000,
          discount: 0,
          tax: 0,
          total: 1000,
          paid: 1000,
          paymentMethod: 'cash',
          items: const [],
        ));
    // مسلَّماً أيضاً (غير ملغى).
    await svc.confirm(userId: w.userId, noteId: n['id'] as int);
    await expectBlocked(() => w.db.voidSalesInvoice(inv));
    // إذنٌ غير مسلَّم آخر ثم إلغاؤه: لا يرفع المنع ما دام الأول قائماً.
    final (inv2, item2) = await invoice(10);
    final n2 = await issue(inv2, item2, 4);
    await expectBlocked(() => w.db.voidSalesInvoice(inv2));
    await svc.cancel(userId: w.userId, noteId: n2['id'] as int, reason: 'خطأ');
    await w.db.voidSalesInvoice(inv2, deletedBy: w.userId);
    final status = await w.db.customSelect(
        'SELECT status AS s FROM sales_invoices WHERE id=$inv2').getSingle();
    expect(status.data['s'], 'voided');
  });

  test('012 لا أثر مالي أو مخزني: الأعداد قبل = بعد الإصدار والتأكيد والإلغاء', () async {
    final (inv, item) = await invoice(10);
    final (inv2, item2) = await invoice(10);
    Future<Map<String, Object?>> snapshot() async {
      Future<Object?> one(String sql) async =>
          (await w.db.customSelect(sql).getSingle()).data['v'];
      return {
        'stock_movements': await one('SELECT COUNT(*) AS v FROM stock_movements'),
        'journal_entries': await one('SELECT COUNT(*) AS v FROM journal_entries'),
        'journal_entry_lines':
            await one('SELECT COUNT(*) AS v FROM journal_entry_lines'),
        'inventory_balances':
            await one('SELECT COUNT(*) AS v FROM inventory_balances'),
        'inventory_qty':
            await one('SELECT COALESCE(SUM(quantity),0) AS v FROM inventory_balances'),
        'products_stock':
            await one('SELECT COALESCE(SUM(current_stock),0) AS v FROM products'),
        'parties_balance':
            await one('SELECT COALESCE(SUM(balance),0) AS v FROM parties'),
        'safe_transactions':
            await one('SELECT COUNT(*) AS v FROM safe_transactions'),
        'safes_balance': await one('SELECT COALESCE(SUM(balance),0) AS v FROM safes'),
      };
    }

    final before = await snapshot();
    final a = await issue(inv, item, 6);
    expect(await snapshot(), before, reason: 'الإصدار');
    await svc.confirm(userId: w.userId, noteId: a['id'] as int);
    expect(await snapshot(), before, reason: 'التأكيد');
    final b = await issue(inv2, item2, 3);
    expect(await snapshot(), before, reason: 'إصدار ثانٍ');
    await svc.cancel(userId: w.userId, noteId: b['id'] as int, reason: 'سبب');
    expect(await snapshot(), before, reason: 'الإلغاء');
  });

  test('013 الحدود: كمية ≤ 0، فاتورة غير موجودة، سطر ليس في الفاتورة، بلا أسطر، تكرار',
      () async {
    final (inv, item) = await invoice(10);
    final (_, otherItem) = await invoice(10);
    await expectRejected(issue(inv, item, 0), 400, kDeliveryBadRequest);
    await expectRejected(issue(inv, item, -1), 400, kDeliveryBadRequest);
    await expectRejected(issue(inv, item, double.nan), 400, kDeliveryBadRequest);
    await expectRejected(issue(99999, item, 1), 404, kDeliveryNoInvoice);
    await expectRejected(issue(inv, otherItem, 1), 400, kDeliveryBadRequest);
    await expectRejected(issue(inv, item, 11), 409, kDeliveryExceeds);
    await expectRejected(
        svc.issue(userId: w.userId, invoiceId: inv, lines: const []),
        400,
        kDeliveryBadRequest);
    await expectRejected(
        svc.issue(
            userId: w.userId,
            invoiceId: inv,
            lines: [DeliveryIssueLine(item, 1), DeliveryIssueLine(item, 2)]),
        400,
        kDeliveryBadRequest);
    expect(await w.db.select(w.db.deliveryNotes).get(), isEmpty);
    expect(await svc.loadInvoice(99999), isNull);
    expect(await svc.loadNote(99999), isNull);
  });

  test('014 إعادة المحاولة بالمفتاح نفسه تعيد الإذن نفسه لا إذناً ثانياً', () async {
    final (inv, item) = await invoice(10);
    final a = await issue(inv, item, 4, rid: 'rid-aaaaaaaa');
    final b = await issue(inv, item, 4, rid: 'rid-aaaaaaaa');
    expect(b['id'], a['id']);
    expect(b['replayed'], true);
    expect((await w.db.select(w.db.deliveryNotes).get()).length, 1);
    expect(await remainingOf(inv, item), 6);
  });

  test('015 اللقطات: الملاحظات والعنوان يُكتبان عند الإصدار، والمستودع والفرع من الفاتورة',
      () async {
    final (inv, item) = await invoice(10);
    final r = await svc.issue(
      userId: w.userId,
      invoiceId: inv,
      lines: [DeliveryIssueLine(item, 3)],
      notes: '  ملاحظة  ',
      deliveryAddress: 'شارع الاختبار',
    );
    final n = (await svc.loadNote(r['id'] as int))!;
    expect(n['notes'], 'ملاحظة');
    expect(n['deliveryAddress'], 'شارع الاختبار');
    expect(n['status'], 'not_delivered');
    expect(n['cancelled'], false);
    final inv0 = await w.db.getSalesInvoiceById(inv);
    final row = await (w.db.select(w.db.deliveryNotes)
          ..where((x) => x.id.equals(r['id'] as int)))
        .getSingle();
    expect(row.warehouseId, inv0!.warehouseId);
    expect(row.branchId, inv0.branchId);
    expect(row.partyId, cust);
    expect(row.userId, w.userId);
    final items = await (w.db.select(w.db.deliveryNoteItems)
          ..where((i) => i.noteId.equals(row.id)))
        .get();
    expect(items.single.qty, 3);
    expect(items.single.orderedQty, 10);
    expect(items.single.invoiceItemId, item);
    // الطول.
    await expectRejected(
        svc.issue(
            userId: w.userId,
            invoiceId: inv,
            lines: [DeliveryIssueLine(item, 1)],
            notes: 'x' * 501),
        400,
        kDeliveryBadRequest);
  });

  test('016 تقدّم التسليم مشتقّ من المؤكَّد فقط (لا حالة مخزَّنة)', () async {
    final (inv, item) = await invoice(10);
    double progress(Map<String, dynamic> j) =>
        (j['deliveryProgress'] as num).toDouble();
    expect(progress((await svc.loadInvoice(inv))!), 0);
    final n = await issue(inv, item, 5);
    expect(progress((await svc.loadInvoice(inv))!), 0, reason: 'المفتوح لا يُحتسب مسلَّماً');
    await svc.confirm(userId: w.userId, noteId: n['id'] as int);
    expect(progress((await svc.loadInvoice(inv))!), 0.5);
    final m = await issue(inv, item, 5);
    await svc.confirm(userId: w.userId, noteId: m['id'] as int);
    expect(progress((await svc.loadInvoice(inv))!), 1);
  });

  test('016-ب الخادم يحمل قيمة السطر (lineTotal) والتقدّم موزون بها', () async {
    final (inv, item) = await invoice(10);
    await w.db.customStatement(
        'UPDATE sales_invoice_items SET total = 1000 WHERE id = $item');
    final one = (await svc.loadInvoice(inv))!;
    expect(((one['lines'] as List).single as Map)['lineTotal'], 1000);
    final n = await issue(inv, item, 10);
    await svc.confirm(userId: w.userId, noteId: n['id'] as int);
    expect(((await svc.loadInvoice(inv))!['deliveryProgress'] as num).toDouble(), 1);
  });

  test('017 قائمة الأذون وبحث الفواتير: غير الملغاة وغير المرتجعة فقط', () async {
    final (inv, item) = await invoice(10);
    final (inv2, _) = await invoice(10);
    await w.db.customStatement("UPDATE sales_invoices SET status='voided' WHERE id=$inv2");
    final found = await svc.searchInvoices('');
    expect(found.map((r) => r['id']), contains(inv));
    expect(found.map((r) => r['id']), isNot(contains(inv2)));
    await issue(inv, item, 2);
    final list = await svc.listNotes();
    expect(list.single['invoiceNumber'], found.firstWhere((r) => r['id'] == inv)['invoiceNumber']);
    expect(list.single['cancelled'], false);
    expect((await svc.listNotes(query: 'لا-يوجد')), isEmpty);
  });

  test('019 DEFECT-122 (مفتوح): مرتجعُ صنفٍ لا يتتبّع المخزون لا يظهر في المطلوب (المصدر stock_movements)', () async {
    final untracked = await w.addProduct('U', price: 50, cost: 20, stock: 100);
    await w.db.customStatement('UPDATE products SET track_inventory = 0 WHERE id = $untracked');
    final (inv, item) = await invoice(10, product: untracked);
    expect(await w.returnItems(inv, untracked, 4), isTrue);
    final j = (await svc.loadInvoice(inv))!;
    final returned = (j['returnedBaseByProduct'] as Map)['$untracked'];
    // السلوكُ الحالي الموثَّق (نفسُ مصدر سقف المرتجع القائم sales_return_cap_dao): لا حركةَ
    // مخزون ⇒ لا مرتجعَ مرئيّ ⇒ المطلوب لا ينقص. يُقلب هذا الاختبارُ حين يُصلَح العيب.
    expect(returned, isNull);
    expect((await issue(inv, item, 7))['noteNumber'], isNotEmpty);
  });

  test('018 حارس نصّي: لا استدعاء للمخزون ولا للقيود في ملفات الإذن', () {
    const files = [
      'lib/services/delivery_note_service.dart',
      'lib/services/api/api_delivery_notes_handler.dart',
      'lib/data/repositories/delivery_note_repository_impl.dart',
      'lib/data/repositories/delivery_note_json.dart',
      'lib/domain/repositories/delivery_note_port.dart',
      'lib/domain/models/delivery_note_draft.dart',
    ];
    final banned = RegExp(
        r'adjustStock|createJournalEntry|INSERT INTO (stock_movements|journal_entries|inventory_balances|safe_transactions)|\.(stockMovements|journalEntries|inventoryBalances|safeTransactions)\b|updateBalance|updatePartyBalance');
    for (final f in files) {
      final code = File(f)
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(banned.hasMatch(code), isFalse, reason: f);
    }
  });
}
