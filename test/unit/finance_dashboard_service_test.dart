// test/unit/finance_dashboard_service_test.dart
//
// `FinanceDashboardService` على قاعدة Drift في الذاكرة:
//  • مستخدمٌ يملك `dashboard_finance_view` («مدير مالي») ⇒ أرقامٌ تطابق الأستاذ.
//  • مستخدمٌ لا يملكها («كاشير») ⇒ `FinanceAccessDenied` **ولا SQL ماليّ**
//    (مراقِبُ استعلاماتٍ يسجّل كلَّ جملة ويُثبَت أنها لا تمسّ جداولَ المال).
//  • حصرُ الفروع: فرعٌ غريب أو نطاقٌ فارغٌ ⇒ أصفار، وبلا SQL ماليّ.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/repositories/reporting_repository_impl.dart';
import 'package:picpos_erp/data/services/finance_dashboard_service.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_models.dart';

/// يسجّل نصَّ كلّ جملةٍ تصل المنفِّذ.
class _SqlSpy extends QueryInterceptor {
  final List<String> statements = [];

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runSelect(e, s, a);
  }

  @override
  Future<void> runCustom(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runCustom(e, s, a);
  }

  @override
  Future<int> runInsert(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runInsert(e, s, a);
  }

  @override
  Future<int> runUpdate(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runUpdate(e, s, a);
  }

  @override
  Future<int> runDelete(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runDelete(e, s, a);
  }
}

/// جداولُ المال التي لا يجوز أن تُقرأ لمن لا يملك الصلاحية.
final _financeTables = RegExp(
  r'journal_entr|sales_invoice|purchase_invoice|safes|parties|op_expenses|'
  r'warehouses|accounts',
);

void main() {
  late _SqlSpy spy;
  late AppDatabase db;
  late FinanceDashboardService svc;
  late int financeUser;
  late int cashierUser;
  late int branch1;
  late int branch2;

  final from = DateTime(2026, 1, 1);
  final to = DateTime(2026, 12, 31, 23, 59, 59);
  FinanceQuery q({int? branchId}) => (from: from, to: to, branchId: branchId);

  Future<int> userWithRole(String roleName, String username) async {
    final role = await (db.select(db.roles)
          ..where((r) => r.name.equals(roleName))
          ..orderBy([(r) => OrderingTerm.asc(r.id)])
          ..limit(1))
        .getSingle();
    return db.createUser(
      username: username,
      password: '$username-pw-123',
      displayName: username,
      roleId: role.id,
    );
  }

  setUp(() async {
    spy = _SqlSpy();
    db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase.memory(
      setup: (d) => d.execute('PRAGMA foreign_keys = ON;'),
    ).interceptWith(spy)));
    svc = FinanceDashboardService(db, ReportingRepositoryImpl(db));
    await db.syncDefaultAccounts();

    financeUser = await userWithRole('مدير مالي', 'fin_mgr');
    cashierUser = await userWithRole('كاشير', 'cashier1');

    branch1 = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع 1', globalId: const Value('gid-fin-br1')));
    branch2 = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع 2', globalId: const Value('gid-fin-br2')));

    final cash = (await db.getAccountByCode('1111'))!.id;
    final revenue = (await db.getAccountByCode('4121'))!.id;
    final rent = (await db.getAccountByCode('623'))!.id;
    // فرع 1: إيراد 100 ومصروف إيجار 30 — فرع 2: إيراد 200.
    await db.createJournalEntry(
      description: 'إيراد فرع 1',
      date: DateTime(2026, 2, 1),
      branchId: branch1,
      lines: [
        JournalLine(accountId: cash, debit: 100),
        JournalLine(accountId: revenue, credit: 100),
      ],
    );
    await db.createJournalEntry(
      description: 'إيجار فرع 1',
      date: DateTime(2026, 2, 2),
      branchId: branch1,
      lines: [
        JournalLine(accountId: rent, debit: 30),
        JournalLine(accountId: cash, credit: 30),
      ],
    );
    await db.createJournalEntry(
      description: 'إيراد فرع 2',
      date: DateTime(2026, 2, 3),
      branchId: branch2,
      lines: [
        JournalLine(accountId: cash, debit: 200),
        JournalLine(accountId: revenue, credit: 200),
      ],
    );

    await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'صندوق ف1',
        balance: const Value(500),
        branchId: Value(branch1)));
    await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'بنك ف2',
        safeType: const Value('bank'),
        balance: const Value(1000),
        branchId: Value(branch2)));

    // ذمم: عميلٌ في فرع 1 بـ120، ومورّدٌ في فرع 2 بـ40.
    await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'عميل ف1',
        balance: const Value(120),
        branchIds: Value('$branch1'),
        isGlobal: const Value(false)));
    await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'مورد ف2',
        isCustomer: const Value(false),
        isSupplier: const Value(true),
        balance: const Value(40),
        branchIds: Value('$branch2'),
        isGlobal: const Value(false)));

    // مرحلةُ الإقلاع المؤجَّلة تعمل على الاتصال نفسِه (microtask) وتقرأ جداولَ
    // مالية؛ نُفرِّغها كلَّها قبل بدء التسجيل كي لا تُحسب على الخدمة.
    await db.select(db.users).get();
    await pumpEventQueue(times: 1000);
    spy.statements.clear();
  });

  tearDown(() => db.close());

  group('مستخدمٌ يملك dashboard_finance_view', () {
    test('summary يطابق قائمة الدخل في الأستاذ لكلّ الفروع', () async {
      final s = await svc.summary(financeUser, q());
      final income = await db.getIncomeStatement(from, to);

      expect(s.netSales, closeTo((income['totalRevenue'] as num).toDouble(), 0.01));
      expect(s.netProfit, closeTo((income['netProfit'] as num).toDouble(), 0.01));
      expect(s.grossProfit, closeTo((income['grossProfit'] as num).toDouble(), 0.01));
      // وبالأرقام المزروعة: 100 + 200 إيراد، 30 مصروف.
      expect(s.netSales, closeTo(300, 0.01));
      expect(s.totalExpenses, closeTo(30, 0.01));
      expect(s.netProfit, closeTo(270, 0.01));
      expect(s.grossMargin, closeTo(100, 0.01));
      expect(s.cashBank.cash, 500);
      expect(s.cashBank.bank, 1000);
    });

    test('summary محصورٌ بنطاق الفروع المسموحة', () async {
      final s = await svc.summary(financeUser, q(), allowedBranchIds: {branch1});
      expect(s.netSales, closeTo(100, 0.01));
      expect(s.totalExpenses, closeTo(30, 0.01));
      expect(s.cashBank.cash, 500);
      expect(s.cashBank.bank, 0, reason: 'بنك الفرع 2 خارج النطاق');
    });

    test('expenseComposition يعيد تركيب المصروفات من الأستاذ', () async {
      final slices = await svc.expenseComposition(financeUser, q());
      expect(slices, hasLength(1));
      expect(slices.single.amount, closeTo(30, 0.01));
      expect(slices.single.percent, closeTo(100, 0.01));
    });

    test('partyBalances مجموع الذمم المحصورة بالفروع (Q2-ب)', () async {
      final all = await svc.partyBalances(financeUser);
      expect(all.receivables, closeTo(120, 0.01));
      expect(all.payables, closeTo(40, 0.01));

      final b1 = await svc.partyBalances(financeUser, allowedBranchIds: {branch1});
      expect(b1.receivables, closeTo(120, 0.01));
      expect(b1.payables, 0, reason: 'مورّد الفرع 2 خارج النطاق');
    });

    test('homeCashTotal لا يُمنَح لصاحب dashboard_finance_view وحدَه '
        '(treasury_balance_view مطلوبٌ أيضاً)', () async {
      // «مدير مالي» لا يملك treasury_balance_view افتراضياً (قرار Q4).
      await expectLater(
        svc.homeCashTotal(financeUser),
        throwsA(isA<FinanceAccessDenied>()
            .having((e) => e.code, 'code', 'treasury_balance_view')),
      );
    });
  });

  group('مستخدمٌ بلا الصلاحية (كاشير)', () {
    Future<void> expectDeniedWithoutFinanceSql(
        Future<Object?> Function() call, String code) async {
      spy.statements.clear();
      await expectLater(
        call(),
        throwsA(isA<FinanceAccessDenied>().having((e) => e.code, 'code', code)),
      );
      final touched =
          spy.statements.where((s) => _financeTables.hasMatch(s)).toList();
      expect(touched, isEmpty,
          reason: 'رُفض الوصول لكن استُعلم من جداول المال:\n$touched');
      expect(spy.statements, isNotEmpty,
          reason: 'فحصُ الصلاحيّة نفسُه يقرأ القاعدة — المراقِبُ يعمل');
    }

    test('summary', () => expectDeniedWithoutFinanceSql(
        () => svc.summary(cashierUser, q()), 'dashboard_finance_view'));
    test('monthlySeries', () => expectDeniedWithoutFinanceSql(
        () => svc.monthlySeries(cashierUser, q()), 'dashboard_finance_view'));
    test('expenseComposition', () => expectDeniedWithoutFinanceSql(
        () => svc.expenseComposition(cashierUser, q()), 'dashboard_finance_view'));
    test('partyBalances', () => expectDeniedWithoutFinanceSql(
        () => svc.partyBalances(cashierUser), 'dashboard_finance_view'));
    test('homeCashTotal', () => expectDeniedWithoutFinanceSql(
        () => svc.homeCashTotal(cashierUser), 'treasury_balance_view'));

    test('مستخدمٌ غيرُ موجود يُرفض كذلك', () => expectDeniedWithoutFinanceSql(
        () => svc.summary(987654, q()), 'dashboard_finance_view'));
  });

  group('حصرُ الفروع يفشل مغلقاً', () {
    test('فرعٌ مختارٌ خارج النطاق ⇒ أصفار وبلا SQL ماليّ', () async {
      spy.statements.clear();
      final s = await svc.summary(financeUser, q(branchId: branch2),
          allowedBranchIds: {branch1});
      expect(s.netSales, 0);
      expect(s.cashBank.total, 0);
      // بعد فحص الصلاحيّة لا استعلامَ ماليّ.
      expect(spy.statements.where((x) => _financeTables.hasMatch(x)), isEmpty);
    });

    test('نطاقٌ فارغ ⇒ أصفار في كلّ الدوالّ', () async {
      final empty = <int>{};
      expect((await svc.summary(financeUser, q(), allowedBranchIds: empty)).netSales, 0);
      expect(await svc.monthlySeries(financeUser, q(), allowedBranchIds: empty), isEmpty);
      expect(await svc.expenseComposition(financeUser, q(), allowedBranchIds: empty), isEmpty);
      expect((await svc.partyBalances(financeUser, allowedBranchIds: empty)).receivables, 0);
    });
  });
}
