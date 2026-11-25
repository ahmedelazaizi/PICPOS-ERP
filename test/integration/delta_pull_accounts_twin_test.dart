// مخطط 201 — عيب الإنتاج «ب» (p1_gate_failures_analysis): سحب الحسابات
// التفاضلي مع الفهرس الفريد الجزئي `ux_accounts_code`.
//
// جهازٌ بذر دليله محلياً (مثلاً 1111) ثم سحب من المضيف حساباً بالرمز نفسه لكن
// بـ`global_id` مختلف (ومعرّف مختلف). قبل الإصلاح: `INSERT OR REPLACE`
// بالمعرّف يصطدم بالفهرس فيسقط الصف في دفتر إعادة المحاولة ولا يصل أبداً.
// بعده: يُدمج الحساب القادم في توأمه المحلي بالرمز فيتبنّى هوية الخادم
// ومعرّفه، وتُعاد كل المراجع المحلية إليه.
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';

void main() {
  late AppDatabase db;
  late int localId; // معرّف حساب 1111 المبذور محلياً
  late String localGid;
  late int hostId; // معرّف حساب 1111 على المضيف (حرّ محلياً)

  setUp(() async {
    db = AppDatabase.forTesting();
    DeltaPullService.instance.initialize(db);
    await db.customStatement('PRAGMA foreign_keys = OFF');
    // بذر محلي: دليل الحسابات الافتراضي يحوي 1111 بمعرّف وهوية محلية.
    var seeded = await db
        .customSelect("SELECT id, global_id FROM accounts WHERE code = '1111' "
            'AND deleted_at IS NULL')
        .getSingleOrNull();
    if (seeded == null) {
      await db.customStatement(
          'INSERT INTO accounts (id, code, name, account_type, global_id) '
          "VALUES (50, '1111', 'الصندوق المحلي', 'asset', 'local-gid-1111')");
      seeded = await db
          .customSelect("SELECT id, global_id FROM accounts WHERE code = '1111'")
          .getSingle();
    }
    localId = seeded.read<int>('id');
    if (seeded.data['global_id'] == null) {
      await db.customStatement(
          "UPDATE accounts SET global_id = 'local-gid-1111' WHERE id = ?",
          [localId]);
    }
    localGid = (await db
            .customSelect('SELECT global_id FROM accounts WHERE id = ?',
                variables: [Variable.withInt(localId)])
            .getSingle())
        .read<String>('global_id');
    final maxId = (await db
            .customSelect('SELECT MAX(id) AS m FROM accounts')
            .getSingle())
        .read<int>('m');
    hostId = maxId + 10;
    // الفهرس الفريد الجزئي كما في المضيف الحديث / الجهاز المرقّى.
    await db.customStatement(
        'CREATE UNIQUE INDEX IF NOT EXISTS ux_accounts_code '
        'ON accounts(code) WHERE deleted_at IS NULL');
    await db.customStatement('PRAGMA foreign_keys = ON');
  });

  tearDown(() => db.close());
  Map<String, dynamic> hostRow({
    int? id,
    String code = '1111',
    String gid = 'host-gid-1111',
    String name = 'الصندوق الرئيسي',
  }) =>
      {
        'id': id ?? hostId,
        'code': code,
        'name': name,
        'account_type': 'asset',
        'account_nature': 'detail',
        'normal_balance': 'debit',
        'level': 1,
        'balance': 0.0,
        'is_system': 1,
        'is_active': 1,
        'is_hidden_from_entries': 0,
        'global_id': gid,
        'last_modified_at': 1700000500,
        'row_version': 3,
      };

  /// يطبّق الصف كما يفعل السحب، ويقيس الفشل المسجَّل في دفتر إعادة المحاولة.
  Future<int> apply(Map<String, dynamic> row) async {
    final ledger = DeltaPullService.instance.retryLedgerForTest..begin('accounts');
    await DeltaPullService.instance.upsertRowForTest('accounts', row);
    return ledger.failuresOf('accounts');
  }

  Future<List<Map<String, Object?>>> rowsByCode(String code) async => (await db
          .customSelect(
              'SELECT id, global_id, name FROM accounts WHERE code = ? '
              'AND deleted_at IS NULL',
              variables: [Variable.withString(code)])
          .get())
      .map((r) => r.data)
      .toList();

  test('حساب 1111 محلي ثم سحب 1111 بهوية ومعرّف مختلفين: بلا فشل ولا تكرار',
      () async {
    expect(localId, isNot(hostId));
    expect(await apply(hostRow()), 0, reason: 'لا فشل في دفتر إعادة المحاولة');

    final rows = await rowsByCode('1111');
    expect(rows, hasLength(1), reason: 'حساب نشط واحد بالرمز 1111');
    expect(rows.single['global_id'], 'host-gid-1111',
        reason: 'تبنّى هوية الخادم');
    expect(rows.single['id'], hostId, reason: 'وتبنّى معرّف الخادم');
    expect(rows.single['name'], 'الصندوق الرئيسي', reason: 'الخادم هو الحَكَم');
  });

  test('المراجع المحلية تتبع الحساب: قيد محلي وحساب ابن يُعاد ربطهما', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    final childId = hostId + 5;
    await db.customStatement(
        'INSERT INTO accounts (id, code, name, account_type, parent_id, '
        "global_id) VALUES (?, '11111', 'ابن الصندوق', 'asset', ?, 'child-gid')",
        [childId, localId]);
    await db.customStatement(
        "INSERT INTO journal_entries (id, entry_number, entry_date, "
        "global_id) VALUES (700, 'JE-700', 1700000000, 'je-700')");
    await db.customStatement(
        'INSERT INTO journal_entry_lines (id, entry_id, account_id, debit, '
        'credit) VALUES (7001, 700, ?, 25, 0)',
        [localId]);
    await db.customStatement('PRAGMA foreign_keys = ON');

    expect(await apply(hostRow()), 0);

    final line = await db
        .customSelect('SELECT account_id FROM journal_entry_lines WHERE id = 7001')
        .getSingle();
    expect(line.data['account_id'], hostId, reason: 'سطر القيد تبع الحساب');
    final child = await db.customSelect(
        'SELECT parent_id FROM accounts WHERE id = ?',
        variables: [Variable.withInt(childId)]).getSingle();
    expect(child.data['parent_id'], hostId, reason: 'الابن تبع أباه');
    final dangling = await db.customSelect('PRAGMA foreign_key_check').get();
    expect(dangling, isEmpty, reason: 'لا مراجع يتيمة');
    expect(await rowsByCode('1111'), hasLength(1));
  });

  test('معرّف الخادم محجوز لحساب محلي آخر: يُزحزَح ولا يُدهَس', () async {
    await db.customStatement(
        'INSERT INTO accounts (id, code, name, account_type, global_id) '
        "VALUES (?, '2222x', 'حساب محلي آخر', 'liability', 'local-gid-2222')",
        [hostId]);

    expect(await apply(hostRow()), 0);

    final mine = await rowsByCode('1111');
    expect(mine.single['id'], hostId);
    final other = await rowsByCode('2222x');
    expect(other, hasLength(1), reason: 'حسابه المحلي لم يُدهَس');
    expect(other.single['global_id'], 'local-gid-2222');
    expect(other.single['id'], isNot(hostId));
  });

  test('الرمز نفسه والمعرّف نفسه بهوية مختلفة: دمج بلا تكرار', () async {
    expect(await apply(hostRow(id: localId)), 0);
    final rows = await rowsByCode('1111');
    expect(rows, hasLength(1));
    expect(rows.single['global_id'], 'host-gid-1111');
    expect(rows.single['id'], localId);
  });

  test('حساب بلا توأم (رمز جديد) يُدرَج كالمعتاد', () async {
    expect(
        await apply(hostRow(id: hostId + 20, code: '9999x', gid: 'host-gid-9')),
        0);
    expect(await rowsByCode('9999x'), hasLength(1));
    final mine = await rowsByCode('1111');
    expect(mine, hasLength(1), reason: 'الحساب المحلي 1111 لم يُمَسّ');
    expect(mine.single['global_id'], localGid);
  });

  test('الحساب القادم محذوفاً لا يدمج توأمه النشط', () async {
    final row = hostRow()..['deleted_at'] = 1700000600;
    await apply(row);
    final rows = await rowsByCode('1111');
    expect(rows, hasLength(1));
    expect(rows.single['global_id'], localGid);
  });
}