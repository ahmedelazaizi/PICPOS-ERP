// المركز المالي بعد إقفال السنة (مراجعة 2026-12-30، ج‑1).
//
// الأستاذ مستمر، فإقفال السنة لا يغيّر الأصول ولا الالتزامات ولا إجمالي حقوق
// الملكية — ينقل النتيجة من «صافي الأرباح» إلى الأرباح المبقاة فقط. فالثابت
// الذي تقيسه هذه الحالات: المركز المالي **بعد** الإقفال يساوي ما كان **قبله**
// في كل تاريخ وكل فلتر، ويبقى متزناً.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

typedef _View = ({
  String name,
  int? branchId,
  List<int>? branchIds,
  Set<int>? allowed,
  int? costCenterId,
});

typedef _Totals = ({double assets, double liabilities, double equity});

class _Books {
  _Books(this.db);

  final AppDatabase db;
  late final int branchA, branchB, ccA, ccB;
  final years = <int, int>{};

  /// الفرع A هو الأدنى رقماً، فقيد الإقفال يقع عليه وعلى مركز تكلفته.
  Future<void> seed({bool endAtMidnight = false}) async {
    await db.syncDefaultAccounts();
    ccA = await _costCenter('BSC-A');
    ccB = await _costCenter('BSC-B');
    final existing = await (db.select(db.branches)
          ..where((b) => b.isActive.equals(true))
          ..orderBy([(b) => OrderingTerm.asc(b.id)])
          ..limit(1))
        .getSingleOrNull();
    branchA = existing?.id ??
        await db
            .into(db.branches)
            .insert(BranchesCompanion.insert(name: 'فرع أ'));
    await (db.update(db.branches)..where((b) => b.id.equals(branchA)))
        .write(BranchesCompanion(costCenterId: Value(ccA)));
    branchB = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع ب', costCenterId: Value(ccB)));
    // السنة المزروعة تتداخل مع سنوات الحالة؛ صفّان لسنة واحدة يعدّانها مرتين.
    await db.delete(db.accountingPeriods).go();
    await db.delete(db.fiscalYears).go();
    for (final year in [2025, 2026, 2027]) {
      final end = endAtMidnight
          ? DateTime(year, 12, 31)
          : DateTime(year, 12, 31, 23, 59, 59, 999);
      years[year] = await db.into(db.fiscalYears).insert(
          FiscalYearsCompanion.insert(
              name: 'السنة المالية $year',
              startDate: DateTime(year, 1, 1),
              endDate: end,
              isCurrent: Value(year == 2025)));
    }
  }

  /// الرمز فريد، وقاعدة PostgreSQL تبقى بين الحالات.
  Future<int> _costCenter(String code) async =>
      (await (db.select(db.costCenters)..where((c) => c.code.equals(code)))
              .getSingleOrNull())
          ?.id ??
      await db
          .into(db.costCenters)
          .insert(CostCentersCompanion.insert(code: code, name: code));

  Future<void> post(String debit, String credit, double amount, DateTime at,
      {bool second = false}) async {
    final dr = await db.getAccountByCode(debit);
    final cr = await db.getAccountByCode(credit);
    await db.createJournalEntry(
      description: 'bs close',
      date: at,
      branchId: second ? branchB : branchA,
      costCenterId: second ? ccB : ccA,
      lines: [
        JournalLine(accountId: dr!.id, debit: amount),
        JournalLine(accountId: cr!.id, credit: amount),
      ],
    );
  }

  /// سنة 2025: الفرع A ‏(sales − expenseA) والفرع B ‏(sales − expenseB)،
  /// ثم حركة في 2026. رأس المال 1500.
  Future<void> activity({double expenseA = 200, double expenseB = 50}) async {
    await post('1111', '311', 1000, DateTime(2025, 1, 5));
    await post('1111', '311', 500, DateTime(2025, 1, 5), second: true);
    await post('1111', '4121', 600, DateTime(2025, 6, 15));
    await post('5211', '1111', expenseA, DateTime(2025, 6, 15));
    await post('1111', '4121', 300, DateTime(2025, 6, 15), second: true);
    await post('5211', '1111', expenseB, DateTime(2025, 6, 15), second: true);
    await post('1111', '4121', 20, DateTime(2025, 12, 31, 15));
    await post('1111', '4121', 100, DateTime(2026, 2, 10));
    await post('5211', '1111', 30, DateTime(2026, 2, 10), second: true);
  }

  Future<void> close(int year) async {
    await db.generatePeriodsForYear(
        years[year]!, DateTime(year, 1, 1), DateTime(year, 12, 31));
    await (db.update(db.accountingPeriods)..where((p) => p.year.equals(year)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    await db.closeFiscalYear(years[year]!, 1);
  }

  List<_View> get views => [
        _view('all'),
        _view('branch A', branchId: branchA),
        _view('branch B', branchId: branchB),
        _view('branches A+B', branchIds: [branchA, branchB]),
        _view('scope B', allowed: {branchB}),
        _view('cost center A', costCenterId: ccA),
        _view('cost center B', costCenterId: ccB),
      ];

  _View _view(String name,
          {int? branchId,
          List<int>? branchIds,
          Set<int>? allowed,
          int? costCenterId}) =>
      (
        name: name,
        branchId: branchId,
        branchIds: branchIds,
        allowed: allowed,
        costCenterId: costCenterId,
      );

  Future<Map<String, dynamic>> sheet(DateTime at, [_View? v]) =>
      db.getBalanceSheet(at,
          branchId: v?.branchId,
          branchIds: v?.branchIds,
          allowedBranchIds: v?.allowed,
          costCenterId: v?.costCenterId);

  static final dates = [
    DateTime(2025, 6, 30),
    DateTime(2025, 12, 30),
    DateTime(2025, 12, 31),
    DateTime(2026, 3, 31),
    DateTime(2026, 12, 31),
    DateTime(2027, 2, 1),
  ];

  /// يقيس كل (فلتر × تاريخ) ويفشل إن لم يكن أحدها متزناً.
  Future<Map<String, _Totals>> snapshot(String stage) async {
    final result = <String, _Totals>{};
    final unbalanced = <String>[];
    for (final view in views) {
      for (final at in dates) {
        final bs = await sheet(at, view);
        final key = '${view.name} @ ${at.toString().substring(0, 10)}';
        final totals = (
          assets: bs['totalAssets'] as double,
          liabilities: bs['totalLiabilities'] as double,
          equity: bs['totalEquity'] as double,
        );
        result[key] = totals;
        if (bs['isBalanced'] != true) unbalanced.add('$key: $totals');
      }
    }
    expect(unbalanced, isEmpty, reason: '$stage\n${unbalanced.join('\n')}');
    return result;
  }
}

double? _equityRow(Map<String, dynamic> bs, {String? code, String? name}) {
  final rows = (bs['equityDetails'] as List).cast<Map<String, dynamic>>().where(
      (r) => code != null ? r['code'] == code : r['name'] == name);
  return rows.isEmpty ? null : rows.single['balance'] as double;
}

const _current = 'صافي الأرباح (دوري)';
const _priorOpen = 'أرباح/خسائر سنوات سابقة غير مُقفلة';

void _same(Map<String, _Totals> after, Map<String, _Totals> before) {
  final changed = [
    for (final key in before.keys)
      if ((after[key]!.assets - before[key]!.assets).abs() > 0.0005 ||
          (after[key]!.liabilities - before[key]!.liabilities).abs() > 0.0005 ||
          (after[key]!.equity - before[key]!.equity).abs() > 0.0005)
        '$key: before ${before[key]} after ${after[key]}',
  ];
  expect(changed, isEmpty, reason: changed.join('\n'));
}

/// [open] يعيد قاعدة بلا قيود ولا سنوات لكل حالة، و[release] يغلقها.
void balanceSheetClosedYearCases(
  Future<AppDatabase> Function() open, {
  required Future<void> Function(AppDatabase db) release,
}) {
  late AppDatabase db;
  late _Books books;

  setUp(() async {
    db = await open();
    books = _Books(db);
  });
  tearDown(() => release(db));

  final yearEnd = DateTime(2025, 12, 31);

  test('ربح: بعد الإقفال يبقى المركز كما كان، والربح مرة واحدة', () async {
    await books.seed();
    await books.activity();
    final income =
        await db.getIncomeStatement(DateTime(2025), DateTime(2025, 12, 31, 23));
    expect(income['netProfit'], closeTo(670, 0.0005));
    final before = await books.snapshot('before close');

    await books.close(2025);

    final atEnd = await books.sheet(yearEnd);
    expect(atEnd['totalEquity'], closeTo(1500 + 670, 0.0005));
    expect(atEnd['totalAssets'],
        closeTo(
            (atEnd['totalLiabilities'] as double) +
                (atEnd['totalEquity'] as double),
            0.0005));
    expect(_equityRow(atEnd, name: _current), closeTo(670, 0.0005));
    expect(_equityRow(atEnd, code: '313') ?? 0, closeTo(0, 0.0005));
    _same(await books.snapshot('after closing 2025'), before);

    // سنة 2026 غير مقفلة وراءنا، و2025 مقفلة: كلٌّ مرة واحدة.
    for (final view in [null, books.views[1], books.views[2]]) {
      final later = await books.sheet(DateTime(2027, 2, 1), view);
      final (closed, open2026) = switch (view?.name) {
        'branch A' => (420.0, 100.0),
        'branch B' => (250.0, -30.0),
        _ => (670.0, 70.0),
      };
      expect(_equityRow(later, code: '313'), closeTo(closed, 0.0005),
          reason: view?.name ?? 'all');
      expect(_equityRow(later, name: _priorOpen), closeTo(open2026, 0.0005),
          reason: view?.name ?? 'all');
    }

    final incomeAfter =
        await db.getIncomeStatement(DateTime(2025), DateTime(2025, 12, 31, 23));
    expect(incomeAfter['netProfit'], income['netProfit']);

    await books.close(2026);
    _same(await books.snapshot('after closing 2025 and 2026'), before);
  });

  test('خسارة: بعد الإقفال يبقى المركز كما كان', () async {
    await books.seed();
    await books.activity(expenseA: 900, expenseB: 350);
    final before = await books.snapshot('before close');

    await books.close(2025);

    final atEnd = await books.sheet(yearEnd);
    expect(_equityRow(atEnd, name: _current), closeTo(-330, 0.0005));
    expect(atEnd['totalEquity'], closeTo(1500 - 330, 0.0005));
    _same(await books.snapshot('after close'), before);
  });

  test('ربح فرعٍ يساوي خسارة الآخر: لا سطر في الأرباح المبقاة والفرع متزن',
      () async {
    await books.seed();
    await books.activity(expenseA: 200, expenseB: 720);
    final before = await books.snapshot('before close');

    await books.close(2025);

    _same(await books.snapshot('after close'), before);
  });

  test('قيد إقفال بلا فرع: عرض الفرع يبقى كما كان', () async {
    await books.seed();
    await books.activity();
    final before = await books.snapshot('before close');

    await books.close(2025);
    await db.customStatement('UPDATE journal_entries SET branch_id = NULL '
        "WHERE reference_type = 'fiscal_close'");

    _same(await books.snapshot('after close'), before);
  });

  test('نهاية سنة مخزّنة 00:00: اليوم الأخير كاملاً والربح مرة واحدة', () async {
    await books.seed(endAtMidnight: true);
    await books.activity();
    final before = await books.snapshot('before close');

    await books.close(2025);

    final atEnd = await books.sheet(yearEnd);
    expect(_equityRow(atEnd, name: _current), closeTo(670, 0.0005));
    _same(await books.snapshot('after close'), before);
  });
}
