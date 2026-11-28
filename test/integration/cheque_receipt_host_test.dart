// P4-ج — مسارُ المضيف لسند القبض بشيك عبر HTTP حقيقيّ (shelf_io على loopback +
// `ApiHandler.buildRouter()`): `POST /api/vouchers/cheque-receipt`.
//
// المقيس: نجاحٌ كاملٌ (سندٌ + ورقتان + خصمٌ) بلا صفٍّ في الصندوق الصادر، حمولةُ
// عميلٍ بمعرّفاتٍ محلّيّةٍ مختلفة، رفضٌ بلا صلاحيةٍ (403) لأيٍّ من الكودين،
// فشلٌ كاملُ التراجع (409/422)، إعادةُ إرسالٍ لا تكرّر، صلاحيةُ **فرع المستند**
// (منعٌ فرديٌّ في فرع يُرفض وفي فرعٍ آخر يُقبل — وفرعُ الجهاز لا يغلب)، وبقاءُ
// المسارات القديمة (سندٌ ثمّ ورقةٌ بطلبين) تعمل لعملاء الإصدار ٢٠٠.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/cheque_receipt_service.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

const _receiptsCode = 'treasury_receipts_create';
const _papersCode = 'commercial_papers_manage';
const _tables = [
  'safe_transactions',
  'commercial_papers',
  'journal_entries',
  'journal_entry_lines',
  'sync_outbox',
];

void main() {
  late AppDatabase db;
  late HttpServer server;
  late HttpClient client;
  late int safeId;
  late int partyId;
  late int b1;
  late int b2;
  const admin = 1;

  Future<void> seed(AppDatabase d) async {
    await d.delete(d.journalEntryLines).go();
    await d.delete(d.journalEntries).go();
    await d.delete(d.safeTransactions).go();
    await d.delete(d.commercialPapers).go();
    await d.delete(d.accountingPeriods).go();
    await d.delete(d.fiscalYears).go();
    await d.delete(d.accountMappings).go();
    await d
        .update(d.safes)
        .write(const SafesCompanion(linkedAccountId: Value(null)));
    await d.delete(d.safes).go();
    await d.delete(d.parties).go();
    await d.syncDefaultAccounts();
    final now = DateTime.now();
    await d.into(d.fiscalYears).insert(FiscalYearsCompanion.insert(
          name: '${now.year}',
          startDate: DateTime(now.year, 1, 1),
          endDate: DateTime(now.year, 12, 31),
          isClosed: const Value(false),
        ));
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    await seed(db);
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    safeId = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'الصندوق',
          balance: const Value(500),
          isDefault: const Value(true),
          safeType: const Value('cash'),
          globalId: const Value('host-safe-gid'),
        ));
    partyId = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل الشيك',
        isCustomer: const Value(true),
        globalId: const Value('host-party-gid')));
    await db.adjustPartyBalance(partyId, 1000);

    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      final uid = int.parse(request.headers['x-test-user']!);
      final dev = request.headers['x-test-device-branch'];
      return router.call(request.change(context: {
        ApiUserCtx.userIdKey: uid,
        if (dev != null) 'lanDeviceBranchId': int.parse(dev),
      }));
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await db.close();
  });

  Future<(int, Map<String, dynamic>)> call(
    String method,
    String path,
    int user,
    Object body, {
    int? deviceBranch,
  }) async {
    final req = await client.openUrl(
        method, Uri.http('127.0.0.1:${server.port}', path));
    req.headers.set('x-test-user', '$user');
    if (deviceBranch != null) {
      req.headers.set('x-test-device-branch', '$deviceBranch');
    }
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(body is String ? body : json.encode(body)));
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Map<String, dynamic> j = {};
    try {
      final d = json.decode(text);
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    return (res.statusCode, j);
  }

  ChequeReceiptRequest req({
    String gid = 'host-cr-1',
    List<(String, double)> cheques = const [('CH-1', 400), ('CH-2', 350)],
    double discount = 50,
    int? branch,
    int? party,
    int? pSafe,
    bool noParty = false,
  }) =>
      ChequeReceiptRequest(
        globalId: gid,
        safeId: pSafe ?? safeId,
        category: 'customer_payment',
        partyId: noParty ? null : (party ?? partyId),
        description: 'تحصيل بشيكات',
        discount: discount,
        operatingBranchId: branch,
        lines: [
          for (final c in cheques)
            ChequeReceiptLine(
              number: c.$1,
              amount: c.$2,
              dueDate: DateTime.now().add(const Duration(days: 30)),
              issueDate: DateTime.now(),
              bankName: 'بنك القياس',
              partyId: noParty ? null : (party ?? partyId),
              notes: 'ترحيل تلقائي',
            ),
        ],
      );

  Future<Map<String, dynamic>> payload(ChequeReceiptRequest r) =>
      ClientChequeReceiptInterceptor.buildPayload(db, r);

  Future<Map<String, Object>> snapshot() async => {
        for (final t in _tables) t: await _count(db, t),
        'safe': (await (db.select(db.safes)..where((s) => s.id.equals(safeId)))
                .getSingle())
            .balance,
        'party': (await (db.select(db.parties)
                  ..where((p) => p.id.equals(partyId)))
                .getSingle())
            .balance,
      };

  Future<int> mkUser(String name, {List<String> roleCodes = const []}) async {
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'دور $name', isSystemRole: const Value(false)));
    for (final code in roleCodes) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(role, p.id);
    }
    final u = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'usr_$name',
        passwordHash: 'x',
        displayName: name,
        roleId: Value(role)));
    await db.setUserBranchAccess(u, [b1, b2]);
    return u;
  }

  Future<void> grant(int user, String code, String effect, int branch) =>
      db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: user,
              permissionCode: code,
              branchId: Value(branch),
              effect: Value(effect)));

  /// مستخدمٌ يملك الكودين في كلّ الفروع (0) إلا [denied] في فرع [deniedAt].
  Future<int> mkOperator(String name, {String? denied, int? deniedAt}) async {
    final u = await mkUser(name);
    await grant(u, _receiptsCode, 'allow', 0);
    await grant(u, _papersCode, 'allow', 0);
    if (denied != null) await grant(u, denied, 'deny', deniedAt!);
    return u;
  }

  const path = '/api/vouchers/cheque-receipt';

  group('(هـ) المضيف — النجاح', () {
    test('٢٠٠: سندٌ + ورقتان + خصمٌ، ولا صفَّ في الصندوق الصادر', () async {
      final before = await snapshot();
      final (s, j) = await call('POST', path, admin, await payload(req()));
      expect(s, 200, reason: '$j');
      expect(j['success'], true);
      expect(j['duplicate'], false);
      expect((j['paperIds'] as List), hasLength(2));
      expect(j['voucherNumber'], isNotEmpty);

      final after = await snapshot();
      expect(after['safe_transactions'], (before['safe_transactions'] as int) + 1);
      expect(after['commercial_papers'], (before['commercial_papers'] as int) + 2);
      expect(after['sync_outbox'], before['sync_outbox'],
          reason: 'الكتابةُ على المضيف فقط: لا صفَّ صادراً');
      expect(after['safe'], before['safe'], reason: 'الشيكُ لا يحرّك الخزنة');
      expect(after['party'], closeTo(1000 - 800, 1e-9),
          reason: '١٠٠٠ − (٤٠٠ + ٣٥٠ + ٥٠)');
      final papers = await db.select(db.commercialPapers).get();
      expect(papers.every((p) => p.sourceVoucherId == j['serverId']), isTrue);
    });

    test('حمولةُ عميلٍ بمعرّفاتٍ محلّيّةٍ مختلفة: يحلّها المضيفُ بالمعرّف العامّ',
        () async {
      final clientDb = AppDatabase.forTesting();
      addTearDown(clientDb.close);
      await seed(clientDb);
      // ضجيجٌ يُزيح المعرّفاتِ المحلّيّةَ للعميل.
      await clientDb.into(clientDb.safes).insert(SafesCompanion.insert(name: 'ضجيج'));
      await clientDb
          .into(clientDb.parties)
          .insert(PartiesCompanion.insert(name: 'ضجيج'));
      final cSafe = await clientDb.into(clientDb.safes).insert(
          SafesCompanion.insert(
              name: 'الصندوق', globalId: const Value('host-safe-gid')));
      final cParty = await clientDb.insertParty(PartiesCompanion.insert(
          name: 'عميل الشيك',
          isCustomer: const Value(true),
          globalId: const Value('host-party-gid')));
      expect(cParty, isNot(partyId));
      final body = await ClientChequeReceiptInterceptor.buildPayload(
          clientDb, req(party: cParty, pSafe: cSafe, gid: 'skew-1'));
      final (s, j) = await call('POST', path, admin, body);
      expect(s, 200, reason: '$j');
      final papers = await db.select(db.commercialPapers).get();
      expect(papers, hasLength(2));
      expect(papers.every((p) => p.partyId == partyId), isTrue,
          reason: 'حُلّ العميلُ بمعرّفه العامّ لا بمعرّفه المحلّيّ');
    });

    test('إعادةُ إرسال الحمولة نفسها: duplicate ولا تكرار', () async {
      final body = await payload(req());
      final (s1, j1) = await call('POST', path, admin, body);
      expect(s1, 200);
      final after = await snapshot();
      final (s2, j2) = await call('POST', path, admin, body);
      expect(s2, 200);
      expect(j2['duplicate'], true);
      expect(j2['serverId'], j1['serverId']);
      expect(j2['paperIds'], j1['paperIds']);
      expect(await snapshot(), after);
    });
  });

  group('(هـ) المضيف — الصلاحية', () {
    test('بلا أيّ صلاحية ⇒ 403 بلا أثر', () async {
      final u = await mkUser('none');
      final before = await snapshot();
      final (s, _) = await call('POST', path, u, await payload(req()));
      expect(s, 403);
      expect(await snapshot(), before);
    });

    for (final (name, only) in [
      ('سند فقط (بلا الأوراق)', _receiptsCode),
      ('أوراق فقط (بلا السند)', _papersCode),
    ]) {
      test('$name ⇒ 403 — الكودان معاً لازمان', () async {
        final u = await mkUser('one_${only.length}_$name', roleCodes: [only]);
        final before = await snapshot();
        final (s, _) = await call('POST', path, u, await payload(req()));
        expect(s, 403);
        expect(await snapshot(), before);
      });
    }

    test('الكودان معاً ⇒ ٢٠٠', () async {
      final u = await mkUser('both', roleCodes: [_receiptsCode, _papersCode]);
      final (s, j) = await call('POST', path, u, await payload(req()));
      expect(s, 200, reason: '$j');
    });

    for (final code in [_receiptsCode, _papersCode]) {
      test('$code بفرع المستند: منعٌ فرديٌّ في فرعٍ يُرفض وفي فرعٍ آخر يُقبل', () async {
        final u = await mkOperator('op_$code', denied: code, deniedAt: b1);
        final before = await snapshot();
        // فرعُ المستند (b1) مرفوضٌ ولو كان فرعُ الجهاز b2: فرعُ المستند يغلب.
        final (s1, _) = await call(
            'POST', path, u, await payload(req(branch: b1, gid: 'br-1')),
            deviceBranch: b2);
        expect(s1, 403, reason: 'منعٌ في فرع المستند');
        expect(await snapshot(), before);
        // فرعٌ آخر مقبولٌ ولو كان فرعُ الجهاز b1.
        final (s2, j2) = await call(
            'POST', path, u, await payload(req(branch: b2, gid: 'br-2')),
            deviceBranch: b1);
        expect(s2, 200, reason: 'مقبولٌ في فرعٍ آخر: $j2');
      });
    }

    test('بلا فرعٍ مرسَل: فرعُ الخزينة هو فرعُ المستند', () async {
      await db.customStatement('UPDATE safes SET branch_id = $b1 WHERE id = $safeId');
      final u = await mkOperator('safe_branch', denied: _receiptsCode, deniedAt: b1);
      final (s, _) = await call('POST', path, u, await payload(req(gid: 'sb-1')));
      expect(s, 403);
    });
  });

  group('(هـ) المضيف — فشلٌ كاملُ التراجع', () {
    Future<void> expectRolledBack(
        Map<String, dynamic> body, int status, String needle) async {
      final before = await snapshot();
      final (s, j) = await call('POST', path, admin, body);
      expect(s, status, reason: '$j');
      expect('${j['error']}', contains(needle));
      expect(await snapshot(), before,
          reason: 'لا سندَ ولا ورقةَ ولا قيدَ ولا خصمَ ولا خزنةَ ولا رصيد');
    }

    test('شيكٌ ثالثٌ مكرَّر مع ورقةٍ سابقة ⇒ 409 وتراجعُ الأولى والثانية', () async {
      await db.createCommercialPaper(
        paperNumber: 'CH-3',
        type: 'cheque',
        direction: 'received',
        partyId: partyId,
        amount: 10,
        issueDate: DateTime.now(),
        dueDate: DateTime.now(),
      );
      await expectRolledBack(
          await payload(req(
              cheques: const [('CH-1', 400), ('CH-2', 350), ('CH-3', 100)])),
          409,
          'موجودة مسبقاً');
    });

    test('حسابُ أوراق القبض غيرُ مربوط ⇒ 422', () async {
      await db.customStatement(
          "DELETE FROM account_mappings WHERE purpose = 'notes_receivable'");
      await db.customStatement(
          "UPDATE accounts SET code = 'X' || code WHERE code = '${AccountingDao.accountPurposes['notes_receivable']}'");
      await expectRolledBack(await payload(req()), 422, 'أوراق القبض');
    });

    test('فترةٌ مقفلة ⇒ 409', () async {
      await db.customStatement('UPDATE fiscal_years SET is_closed = 1');
      await expectRolledBack(await payload(req()), 409, 'مغلقة');
    });

    test('طرفٌ غائب ⇒ 422 برسالةٍ عربيّة', () async {
      await expectRolledBack(await payload(req(noParty: true)), 422, 'العميل');
    });

    test('جسمٌ تالف ⇒ 400', () async {
      final (s, _) = await call('POST', path, admin, '{not json');
      expect(s, 400);
    });
  });

  group('(و) المسارات القديمة تعمل لعملاء ٢٠٠ القدامى', () {
    test('سندٌ ثمّ ورقةٌ بطلبين: /api/vouchers/receipt و/api/commercial-papers',
        () async {
      final voucherPayload = await ClientVoucherInterceptor.buildPayload(
        db,
        isReceipt: true,
        transfer: false,
        globalId: 'legacy-v-1',
        amount: 300,
        category: 'customer_payment',
        partyId: partyId,
        safeId: safeId,
        paperType: 'cheque',
      );
      final (s1, j1) = await call(
          'POST', '/api/vouchers/receipt', admin, voucherPayload);
      expect(s1, 200, reason: '$j1');
      expect(await _count(db, 'safe_transactions'), 1);

      final (s2, j2) = await call('POST', '/api/commercial-papers', admin, {
        'paperNumber': 'OLD-1',
        'type': 'cheque',
        'direction': 'received',
        'partyId': partyId,
        'partyGlobalId': 'host-party-gid',
        'amount': 300,
        'issueDate': DateTime.now().toIso8601String(),
        'dueDate': DateTime.now().add(const Duration(days: 30)).toIso8601String(),
        'globalId': 'legacy-p-1',
      });
      expect(s2, 200, reason: '$j2');
      expect(await _count(db, 'commercial_papers'), 1);
      expect(
          (await (db.select(db.parties)..where((p) => p.id.equals(partyId)))
                  .getSingle())
              .balance,
          closeTo(700, 1e-9),
          reason: 'المسارُ القديم: العميلُ يُخصَم مرّةً واحدةً بقيد الورقة');
    });
  });
}

Future<int> _count(AppDatabase db, String table) async =>
    (await db.customSelect('SELECT COUNT(*) AS v FROM $table').getSingle())
        .data['v'] as int;
