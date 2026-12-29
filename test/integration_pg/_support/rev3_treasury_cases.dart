// أ4/أ5/أ6 — الخزينة: تحويلٌ سالب أو للخزنة نفسها، سندٌ سالب، ومصروفٌ لعميل.
// تعمل على المحركين: test/integration/rev3_treasury_guards_test.dart و
// test/integration_pg/rev3_treasury_guards_pg_test.dart.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

void defineRev3TreasuryCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late Safe cash;
  late Safe bank;
  var seq = 0;

  setUp(() async {
    db = await open();
    await db.syncDefaultAccounts();
    cash = (await db.getDefaultSafeByType('cash'))!;
    bank = (await db.getDefaultSafeByType('bank'))!;
    await db.adjustSafeBalance(cash.id, 1000);
    await db.adjustSafeBalance(bank.id, 1000);
  });
  tearDown(() => close());

  Future<int> user(List<String> codes) async {
    final n = ++seq;
    final role = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'rev3-role-$n', isSystemRole: const Value(false)));
    for (final code in codes) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(role, p.id);
    }
    return db.createUser(
        username: 'rev3_user_$n',
        password: 'rev3-password-$n',
        displayName: 'rev3 $n',
        roleId: role);
  }

  Future<(int, String)> post(
      int userId, String path, Map<String, Object?> body) async {
    final res = await ApiHandler(db).buildRouter().call(Request(
        'POST', Uri.parse('http://host$path'),
        body: jsonEncode(body),
        context: {ApiUserCtx.userIdKey: userId}));
    return (res.statusCode, await res.readAsString());
  }

  Future<double> balance(int safeId) async =>
      (await db.getSafeById(safeId))!.balance;
  Future<double> owed(int partyId) async =>
      (await db.getPartyById(partyId))!.balance;
  Future<int> movements() async =>
      (await db.select(db.safeTransactions).get()).length;

  Future<int> party(String name, {bool supplier = false}) => db.insertParty(
      PartiesCompanion.insert(
          name: name,
          isCustomer: Value(!supplier),
          isSupplier: Value(supplier)));

  group('أ4 تحويل الخزنات', () {
    test('مبلغ -500 أو 0 أو للخزنة نفسها: 422 ولا يتحرك شيء', () async {
      final u = await user([PermissionCodes.treasuryTransfer]);
      final before = await movements();
      for (final (from, to, amount) in [
        (cash.id, bank.id, -500),
        (cash.id, bank.id, 0),
        (cash.id, cash.id, 500),
      ]) {
        final (status, body) = await post(u, '/api/safes/transfer',
            {'fromSafeId': from, 'toSafeId': to, 'amount': amount});
        expect(status, 422, reason: '$amount → $body');
      }
      expect(await balance(cash.id), closeTo(1000, 0.0005));
      expect(await balance(bank.id), closeTo(1000, 0.0005));
      expect(await movements(), before);
    });

    test('وجهةٌ في فرعٍ ليس للمستخدم: 403 ولا يتحرك شيء', () async {
      final mine = await db
          .into(db.branches)
          .insert(BranchesCompanion.insert(name: 'rev3 mine'));
      final other = await db
          .into(db.branches)
          .insert(BranchesCompanion.insert(name: 'rev3 other'));
      final u = await user([PermissionCodes.treasuryTransfer]);
      await db.into(db.userBranchAccess).insert(
          UserBranchAccessCompanion.insert(userId: u, branchId: mine));
      final foreign = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'rev3 foreign', branchId: Value(other)));
      final (status, body) = await post(u, '/api/safes/transfer',
          {'fromSafeId': bank.id, 'toSafeId': foreign, 'amount': 100});
      expect(status, 403, reason: body);
      expect(await balance(bank.id), closeTo(1000, 0.0005));
      expect(await balance(foreign), 0);
    });
  });

  group('أ5 سند سالب', () {
    test('دالتا DAO ترفضان مبلغاً ≤ 0 وخصماً سالباً', () async {
      final c = await party('rev3 عميل');
      final before = await movements();
      for (final (amount, discount) in [(-100.0, 0.0), (0.0, 0.0), (10.0, -5.0)]) {
        await expectLater(
            db.createReceiptVoucher(
                amount: amount,
                discount: discount,
                category: 'customer_payment',
                partyId: c,
                safeId: cash.id),
            throwsA(anything),
            reason: 'قبض $amount خصم $discount');
        await expectLater(
            db.createPaymentVoucher(
                amount: amount,
                discount: discount,
                category: 'other',
                safeId: cash.id),
            throwsA(anything),
            reason: 'صرف $amount خصم $discount');
      }
      expect(await balance(cash.id), closeTo(1000, 0.0005));
      expect(await owed(c), 0);
      expect(await movements(), before);
    });

    test('POST قبض -100 بصلاحية القبض وحدها: 422 والخزنة والعميل كما هما',
        () async {
      final u = await user([PermissionCodes.treasuryReceiptsCreate]);
      final c = await party('rev3 عميل2');
      final (status, body) = await post(u, '/api/vouchers/receipt', {
        'globalId': 'rev3-neg-1',
        'mode': 'standard',
        'amount': -100,
        'category': 'customer_payment',
        'partyId': c,
        'safeId': cash.id,
      });
      expect(status, 422, reason: body);
      expect(await balance(cash.id), closeTo(1000, 0.0005));
      expect(await owed(c), 0);
    });
  });

  group('ح8/ح9/ح10 تحصيل الشيك', () {
    Future<int> cheque(int partyId, String no) => db.createCommercialPaper(
          paperNumber: no,
          type: 'cheque',
          direction: 'received',
          partyId: partyId,
          amount: 500,
          issueDate: DateTime.now(),
          dueDate: DateTime.now().add(const Duration(days: 5)),
        );

    Future<int> till(String name, {int? branch}) => db
        .into(db.safes)
        .insert(SafesCompanion.insert(
            name: name,
            safeType: const Value('cash'),
            branchId: Value(branch)));

    test('ح8: محصِّل فرع ب يدخل شيكه خزنةَ فرعه لا الافتراضية', () async {
      final a = await db
          .into(db.branches)
          .insert(BranchesCompanion.insert(name: 'rev3 A'));
      final b = await db
          .into(db.branches)
          .insert(BranchesCompanion.insert(name: 'rev3 B'));
      await (db.update(db.safes)..where((s) => s.id.equals(cash.id)))
          .write(SafesCompanion(branchId: Value(a)));
      final bSafe = await till('rev3 B till', branch: b);
      final u = await user([]);
      await db.into(db.userBranchAccess).insert(
          UserBranchAccessCompanion.insert(userId: u, branchId: b));
      final id = await cheque(await party('rev3 عميل5'), 'R3-1');

      await db.changePaperStatus(
          paperId: id, newStatus: 'cashed', changedBy: u);

      expect(await balance(bSafe), closeTo(500, 0.0005));
      expect(await balance(cash.id), closeTo(1000, 0.0005));
    });

    test('ح8: من له صندوق يُحصَّل في صندوقه', () async {
      final u = await user([]);
      final drawer =
          await db.createUserCashDrawer(userId: u, actorUserId: 1);
      final id = await cheque(await party('rev3 عميل6'), 'R3-2');

      await db.changePaperStatus(
          paperId: id, newStatus: 'cashed', changedBy: u);

      expect(await balance(drawer), closeTo(500, 0.0005));
      expect(await balance(cash.id), closeTo(1000, 0.0005));
    });

    test('ن11: كل خزائن النقد أدراج لغيره: يُطلب منه الاختيار، لا «لا يوجد»',
        () async {
      final holder = await user([]);
      final theirs =
          await db.createUserCashDrawer(userId: holder, actorUserId: 1);
      await (db.update(db.safes)
            ..where((s) =>
                s.safeType.equals('cash') & s.id.equals(theirs).not()))
          .write(const SafesCompanion(isActive: Value(false)));
      final manager = await user([PermissionCodes.treasuryManage]);
      final id = await cheque(await party('ن11 عميل'), 'N11-1');

      await expectLater(
          db.changePaperStatus(
              paperId: id, newStatus: 'cashed', changedBy: manager),
          throwsA(isA<CashDrawerException>()
              .having((e) => e.code, 'code', 'cash_safe_choice_needed')
              .having((e) => e.message, 'message',
                  allOf(contains('اختر'), isNot(contains('لا يوجد'))))));
      expect((await db.getCommercialPaper(id))!.status, 'pending');

      // والمخرج الذي تذكره الرسالة يعمل.
      final account = (await db.getSafeById(theirs))!.linkedAccountId!;
      await db.changePaperStatus(
          paperId: id,
          newStatus: 'cashed',
          changedBy: manager,
          counterAccountId: account);
      expect(await balance(theirs), closeTo(500, 0.0005));
    });

    test('ن11: بلا أي خزنة نقد تبقى رسالة «لا يوجد صندوق نقدي»', () async {
      await (db.update(db.safes)..where((s) => s.safeType.equals('cash')))
          .write(const SafesCompanion(isActive: Value(false)));
      final manager = await user([PermissionCodes.treasuryManage]);
      final id = await cheque(await party('ن11 عميل2'), 'N11-2');
      await expectLater(
          db.changePaperStatus(
              paperId: id, newStatus: 'cashed', changedBy: manager),
          throwsA(predicate((e) => '$e'.contains('لا يوجد صندوق نقدي'))));
    });

    test('ح8: صاحب صندوق لا يقبض على صندوق غيره باختيار حسابه', () async {
      final mine = await user([]);
      final other = await user([]);
      await db.createUserCashDrawer(userId: mine, actorUserId: 1);
      final theirs =
          await db.createUserCashDrawer(userId: other, actorUserId: 1);
      final account = (await db.getSafeById(theirs))!.linkedAccountId!;
      final id = await cheque(await party('rev3 عميل7'), 'R3-3');

      await expectLater(
          db.changePaperStatus(
              paperId: id,
              newStatus: 'cashed',
              changedBy: mine,
              counterAccountId: account),
          throwsA(isA<CashDrawerException>()));
      expect(await balance(theirs), 0);
      expect((await db.getCommercialPaper(id))!.status, 'pending');
    });

    test('ح9: الحساب المختار يحرّك خزنته مع القيد', () async {
      final manager = await user([PermissionCodes.treasuryManage]);
      final holder = await user([]);
      final second =
          await db.createUserCashDrawer(userId: holder, actorUserId: 1);
      final account = (await db.getSafeById(second))!.linkedAccountId!;
      final id = await cheque(await party('rev3 عميل8'), 'R3-4');

      await db.changePaperStatus(
          paperId: id,
          newStatus: 'cashed',
          changedBy: manager,
          counterAccountId: account);

      expect(await balance(second), closeTo(500, 0.0005));
      expect(await balance(cash.id), closeTo(1000, 0.0005));
      final debit = await db.customSelect(
          'SELECT SUM(debit) AS d FROM journal_entry_lines '
          'WHERE account_id = ?',
          variables: [Variable<int>(account)]).getSingle();
      expect((debit.data['d'] as num).toDouble(), closeTo(500, 0.0005));
    });

    test('ح10: المجيَّر لا يرتدّ، وأوراق القبض ودين المورد كما هما', () async {
      final u = await user([]);
      final c = await party('rev3 عميل9');
      final s = await party('rev3 مورد2', supplier: true);
      final id = await cheque(c, 'R3-5');
      await db.changePaperStatus(
          paperId: id,
          newStatus: 'endorsed',
          changedBy: u,
          endorsedToPartyId: s);
      final before = (await owed(c), await owed(s));
      final entries = (await db.select(db.journalEntries).get()).length;

      await expectLater(
          db.changePaperStatus(
              paperId: id, newStatus: 'bounced', changedBy: u),
          throwsStateError);

      expect((await owed(c), await owed(s)), before);
      expect((await db.select(db.journalEntries).get()).length, entries);
    });
  });

  group('أ6 مصروف البيع لعميل', () {
    Map<String, Object?> expense(int partyId, String gid,
            [String category = 'other_expense']) =>
        {
          'amount': 50,
          'category': category,
          'partyId': partyId,
          'safeId': cash.id,
          'globalId': gid,
        };

    test('pos_expense وحدها: صرف 50 لعميل بفئة مصروف مرفوض', () async {
      final u = await user([PermissionCodes.posExpense]);
      final c = await party('rev3 عميل3');
      final (status, body) =
          await post(u, '/api/expenses', expense(c, 'rev3-exp-1'));
      expect(status, 403, reason: body);
      expect(await balance(cash.id), closeTo(1000, 0.0005));
      expect(await owed(c), 0);
    });

    test('pos_expense وحدها: الصرف لمورّد كما كان', () async {
      final u = await user([PermissionCodes.posExpense]);
      final s = await party('rev3 مورد', supplier: true);
      final (status, body) =
          await post(u, '/api/expenses', expense(s, 'rev3-exp-2'));
      expect(status, 200, reason: body);
      expect(await balance(cash.id), closeTo(950, 0.0005));
    });

    test('من له سند الصرف يبقى يصرف للعميل من حوار السند', () async {
      final u = await user([
        PermissionCodes.posExpense,
        PermissionCodes.treasuryPaymentsCreate,
      ]);
      final c = await party('rev3 عميل4');
      final (status, body) =
          await post(u, '/api/expenses', expense(c, 'rev3-exp-3'));
      expect(status, 200, reason: body);
      expect(await balance(cash.id), closeTo(950, 0.0005));
    });
  });
}
