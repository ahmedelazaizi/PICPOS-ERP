// ═══════════════════════════════════════════════════════════════════════════
// خط أساس فهرس منع تكرار القيد الآلي `idx_je_autopost_dedup` (ج-6 الخطوة 1).
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/w1_gate_analysis.md القسم (ج) «ج-3 وج-4 وج-6». اختبار تجميد:
// يثبّت ما يفعله الفهرس اليوم قبل أي تغيير (ف3 «وسم الأصل المستبدَل» يُنفَّذ لاحقاً).
// لا تغيير في lib/. فرع PG في test/integration_pg/je_dedup_baseline_pg_test.dart.
//
//  (أ) قيدان آليان (T, X) على SQLite ⇒ `UNIQUE constraint failed` (الفهرس موجود).
//  (ج) عميل شكله v201 (يحمل الفهرس بشكل v177) يسحب قيداً ثانياً بالزوج نفسه ⇒
//      فشل UNIQUE وتسجيله في دفتر الإعادة ثم الرسالة الميتة (بكم محاولة: يُقاس).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/delta_pull_retry_ledger.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  // ═══════════════════════════════════════════════════════════════════════
  group('(أ) SQLite: الفهرس موجود ويرفض القيد الآلي الثاني (T, X)', () {
    late AppDatabase db;
    var seq = 0;

    setUp(() async {
      db = AppDatabase.forTesting();
      await db.syncDefaultAccounts();
    });
    tearDown(() => db.close());

    Future<void> insertJe(String type, int refId,
        {bool auto = true, bool deleted = false}) {
      seq++;
      return db.into(db.journalEntries).insert(JournalEntriesCompanion.insert(
            entryNumber: 'JE-DEDUP-$seq',
            entryDate: DateTime(2026, 1, 15),
            referenceType: Value(type),
            referenceId: Value(refId),
            isAutoPosted: Value(auto),
            isDeleted: Value(deleted),
            globalId: Value('gid-dedup-$seq'),
          ));
    }

    Future<Object?> attempt(Future<void> Function() f) async {
      try {
        await f();
        return null;
      } catch (e) {
        return e;
      }
    }

    test('شكل الفهرس على القاعدة: جزئي فريد بقائمة الاستثناءات الثماني (شكل v177)',
        () async {
      final row = await db.customSelect(
        "SELECT sql FROM sqlite_master WHERE type='index' "
        "AND name='idx_je_autopost_dedup'",
      ).getSingleOrNull();
      expect(row, isNotNull, reason: 'الفهرس موجود على SQLite');
      final sql = row!.data['sql'] as String;
      // ignore: avoid_print
      print('[W1] je-dedup index sql=$sql');
      expect(sql, contains('UNIQUE'));
      expect(sql, contains('(reference_type, reference_id)'));
      expect(sql, contains('is_auto_posted = 1'));
      for (final t in const [
        'sales_return',
        'purchase_return',
        'sale',
        'commercial_paper',
        'partial_collection',
        'asset_depreciation',
        'asset_transfer',
        'asset_revaluation',
      ]) {
        expect(sql, contains("'$t'"), reason: 'مستثنى: $t');
      }
      expect(sql, isNot(contains('is_deleted')),
          reason: 'الشرط بلا is_deleted: يشمل المحذوف ناعماً (ج-5 تنبيه)');
    });

    test('(purchase, X) آلي مرتين ⇒ UNIQUE constraint failed ويبقى قيد واحد',
        () async {
      await insertJe('purchase', 7001);
      final err = await attempt(() => insertJe('purchase', 7001));
      // ignore: avoid_print
      print('[W1] je-dedup second (purchase,7001) error=$err');
      expect(err, isNotNull);
      expect(err.toString(), contains('UNIQUE constraint failed'));
      expect(err.toString(),
          contains('journal_entries.reference_type, journal_entries.reference_id'),
          reason: 'من الفهرس الجزئي لا من global_id');
      final n = await db.customSelect(
        "SELECT COUNT(*) c FROM journal_entries WHERE reference_type='purchase' "
        'AND reference_id = 7001',
      ).getSingle();
      expect(n.data['c'], 1);
    });

    test('أنواع المراجع غير المستثناة تصطدم كلها (ج-2): اليوم والجديدة غير المعلنة',
        () async {
      // الأنواع التي تصطدم بنمط «الجديد مع الأصل» في ج-2، + الجديدان في 202
      // اللذان لو أُنشئا آليين بلا إدراجهما في القائمة لاصطدما.
      for (final t in const [
        'purchase',
        'purchase_invoice',
        'negative_stock_cost_adjustment',
        'payroll_run',
        'salary_payment',
        'treasury_voucher', // جديد في 202 (غير موجود اليوم): يُرصد سلوك الفهرس معه
        'cost_recalc', // جديد في 202
      ]) {
        final ref = 7100 + t.length;
        await insertJe(t, ref);
        final err = await attempt(() => insertJe(t, ref));
        expect(err.toString(), contains('UNIQUE constraint failed'),
            reason: '$t يصطدم');
      }
    });

    test('المستثناة الثماني (مثال: sale, sales_return) تمرّ مرتين بلا اصطدام',
        () async {
      for (final t in const ['sale', 'sales_return', 'purchase_return']) {
        await insertJe(t, 7200);
        await insertJe(t, 7200);
      }
      final n = await db.customSelect(
        'SELECT COUNT(*) c FROM journal_entries WHERE reference_id = 7200',
      ).getSingle();
      expect(n.data['c'], 6);
    });

    test('القيد غير الآلي (سندات القبض/الصرف النقدية) خارج الفهرس: يمرّ مرتين',
        () async {
      await insertJe('receipt_voucher', 7300, auto: false);
      await insertJe('receipt_voucher', 7300, auto: false);
      final n = await db.customSelect(
        "SELECT COUNT(*) c FROM journal_entries WHERE reference_type = "
        "'receipt_voucher' AND reference_id = 7300",
      ).getSingle();
      expect(n.data['c'], 2,
          reason: 'حمايتها الوحيدة global_id الحتمي (أ-5) لا الفهرس');
    });

    test('المحذوف ناعماً يظل يحجز الزوج (الشرط بلا is_deleted)', () async {
      await insertJe('purchase', 7400, deleted: true);
      final err = await attempt(() => insertJe('purchase', 7400));
      expect(err.toString(), contains('UNIQUE constraint failed'));
    });

    test('global_id مكرر يُرفض هو الآخر (فريد على العمود)', () async {
      await db.into(db.journalEntries).insert(JournalEntriesCompanion.insert(
          entryNumber: 'JE-G-1',
          entryDate: DateTime(2026, 1, 15),
          globalId: const Value('same-gid')));
      final err = await attempt(() => db.into(db.journalEntries).insert(
          JournalEntriesCompanion.insert(
              entryNumber: 'JE-G-2',
              entryDate: DateTime(2026, 1, 15),
              globalId: const Value('same-gid'))));
      expect(err.toString(), contains('UNIQUE constraint failed'));
      expect(err.toString(), contains('journal_entries.global_id'));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('(ج) عميل شكله v201 يسحب قيداً ثانياً بالزوج نفسه (purchase, X)', () {
    late AppDatabase client;
    late HttpServer server;
    late int accA;
    late int accB;

    const refX = 555;
    const localJeId = 801; // الأصل عند العميل (آلي، (purchase, 555))
    const hostJeId = 802; // الجديد من المضيف: الزوج نفسه، global_id مختلف

    Map<String, dynamic> hostRow() => {
          'id': hostJeId,
          'entry_number': 'JE-802',
          'entry_date': 1768464000,
          'description': 'قيد شراء جديد (مضيف 202 افتراضي)',
          'reference_type': 'purchase',
          'reference_id': refX,
          'is_posted': 1,
          'is_auto_posted': 1,
          'is_deleted': 0,
          'global_id': 'je-purchase-G-post-r1',
          'last_modified_at': 1768464100,
          'lines': [
            {
              'id': 9101,
              'entry_id': hostJeId,
              'account_id': accA,
              'debit': 1200.0,
              'credit': 0.0,
            },
            {
              'id': 9102,
              'entry_id': hostJeId,
              'account_id': accB,
              'debit': 0.0,
              'credit': 1200.0,
            },
          ],
        };

    setUp(() async {
      HttpOverrides.global = null;
      DiagnosticLogger.enableTestMode();
      client = AppDatabase.forTesting();
      await client.syncDefaultAccounts();
      // العميل يحمل الفهرس بشكل v177 (ما سيبقى عليه عميل 200/201).
      await client.customStatement(kCreateJeAutopostDedupIndexSql);
      final accs = await client.customSelect(
        "SELECT id FROM accounts WHERE code IN ('1136','211') ORDER BY code",
      ).get();
      accA = accs.first.read<int>('id');
      accB = accs.last.read<int>('id');
      await client.customStatement('PRAGMA foreign_keys = OFF');
      await client.customStatement(
        'INSERT INTO journal_entries (id, entry_number, entry_date, '
        'description, reference_type, reference_id, is_posted, is_auto_posted, '
        "is_deleted, global_id) VALUES ($localJeId, 'JE-801', 1768464000, "
        "'الأصل', 'purchase', $refX, 1, 1, 0, 'je-purchase-G-post')",
      );
      await client.customStatement(
        'INSERT INTO journal_entry_lines (id, entry_id, account_id, debit, credit) '
        'VALUES (9001, $localJeId, $accA, 1000, 0), '
        '(9002, $localJeId, $accB, 0, 1000)',
      );
      await client.customStatement('PRAGMA foreign_keys = ON');

      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((req) async {
        final rows = [hostRow()];
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'rows': rows,
          'count': rows.length,
          'serverTime': 7000,
          'hasMore': false,
        }));
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      await client.close();
    });

    test('تطبيق مباشر: يفشل UNIQUE ويُسجَّل في دفتر الإعادة (لا يُدرج القيد)',
        () async {
      DeltaPullService.instance.initialize(client);
      final ledger = DeltaPullService.instance.retryLedgerForTest
        ..begin('journal_entries');
      await DeltaPullService.instance
          .upsertRowForTest('journal_entries', hostRow());
      expect(ledger.failuresOf('journal_entries'), 1,
          reason: 'فشل واحد مسجَّل في الدورة');
      final n = await client.customSelect(
        'SELECT COUNT(*) c FROM journal_entries WHERE reference_id = $refX',
      ).getSingle();
      expect(n.data['c'], 1, reason: 'بقي الأصل وحده: الجديد لم يُدرَج');
      final committed = await ledger.commit(client, 'journal_entries');
      expect(committed, isFalse, reason: 'المؤشر محتجز بعد أول فشل');
      final stored = await ledger.load(client);
      // ignore: avoid_print
      print('[W1] je-dedup ledger after 1st failure=$stored');
      expect(stored.keys, ['journal_entries#$hostJeId']);
      expect(stored.values.single['err'],
          contains('UNIQUE constraint failed'));
      expect(stored.values.single['n'], 1);
    });

    test('سحب كامل pullTable: يُحتجز المؤشر ثم رسالة ميتة؛ تُقاس المحاولات '
        'والأثر على دفتر العميل', () async {
      final ns = NetworkService.instance;
      ns.debugSetModeForTests(NetworkMode.client);
      ns.setServerAddress('127.0.0.1', port: server.port);
      // journal_entries جدول معاملاتي مقيَّد بالفرع: لا يُسحب بلا توكن جلسة
      // (delta_pull_service.dart:668-673). توكن وهمي يكفي لخادم الحلقة المحلية.
      SyncInterceptor.currentUserId = 1;
      ServerProxy.instance.setSessionToken(1, 'w1-test-token');
      addTearDown(() {
        ns.debugSetModeForTests(NetworkMode.standalone);
        ServerProxy.instance.clearSessions();
        SyncInterceptor.currentUserId = null;
      });
      final svc = DeltaPullService.instance;
      svc.initialize(client);
      final l = svc.retryLedgerForTest;
      var t = DateTime(2026, 11, 12, 10);
      l.clock = () => t;
      addTearDown(() => l.clock = DateTime.now);

      Future<String?> wm() => client.getSettingValue('_watermark__journal_entries');
      var deadAt = -1;
      final trail = <String>[];
      for (var i = 1; i <= 8; i++) {
        final n = await svc.pullTable('journal_entries');
        final held = (await l.load(client)).keys.toList();
        final dead = await client.select(client.syncConflictLog).get();
        trail.add('attempt$i fetched=$n held=$held watermark=${await wm()} '
            'deadLetters=${dead.length}');
        if (deadAt < 0 && dead.isNotEmpty) deadAt = i;
        t = t.add(const Duration(minutes: 1));
        if (deadAt > 0 && i >= deadAt + 1) break;
      }
      // ignore: avoid_print
      print('[W1] je-dedup pull trail: ${trail.join(' ‖ ')}');

      expect(deadAt, DeltaPullRetryLedger.maxAttempts,
          reason: 'الرسالة الميتة عند المحاولة الخامسة');
      final dead = await client.select(client.syncConflictLog).get();
      expect(dead.single.resolution, 'dead_letter');
      expect(dead.single.conflictTable, 'journal_entries');
      expect(dead.single.recordId, '$hostJeId');
      expect(dead.single.reason, contains('UNIQUE constraint failed'));
      expect(await wm(), '7000', reason: 'المؤشر تقدّم بعد الرسالة الميتة');
      expect(DiagnosticLogger.testLog.join('\n'),
          contains('[SYNC-DEAD-LETTER] table=journal_entries id=$hostJeId'));

      // أثر الفشل على دفتر العميل (يُثبَّت كما هو):
      final je = await client.customSelect(
        'SELECT global_id g FROM journal_entries WHERE reference_id = $refX',
      ).get();
      expect(je.map((r) => r.data['g']), ['je-purchase-G-post'],
          reason: 'العميل يحمل الأصل وحده؛ القيد الصحيح الجديد لم يصل أبداً');
      final orphans = (await client.customSelect(
        'SELECT COUNT(*) c FROM journal_entry_lines l '
        'LEFT JOIN journal_entries e ON e.id = l.entry_id WHERE e.id IS NULL',
      ).getSingle())
          .data['c'];
      final linesOfFailed = (await client.customSelect(
        'SELECT COUNT(*) c FROM journal_entry_lines WHERE entry_id = $hostJeId',
      ).getSingle())
          .data['c'];
      // ignore: avoid_print
      print('[W1] je-dedup client state: orphanLines=$orphans '
          'linesOfFailedHeader=$linesOfFailed');
      expect(orphans, isNotNull);
      expect(linesOfFailed, isNotNull);
    }, timeout: const Timeout(Duration(seconds: 90)));
  });
}
