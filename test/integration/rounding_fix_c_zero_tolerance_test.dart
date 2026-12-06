// ═══════════════════════════════════════════════════════════════════════════
// ح-5 الخطوة (ج): قلب حد التوازن إلى صفر — «أي قيد غير متوازن بوحدة صغرى
// واحدة يُرفض قبل الترحيل، ولا يُرحَّل أي باقٍ إلى حساب فروق التقريب».
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_fix_c_report.md.
//   (أ) الكاتب يرفض باقي وحدة صغرى واحدة (±1، ±2، ±10) بالجزأين العربيين
//       المحفوظين + نوع المرجع والباقي، بلا سطر على rounding_difference وبلا
//       قيد نصف محفوظ.
//   (ب) الكاتب يقبل القيد المتوازن تماماً (مبالغ عدائية بثلاث خانات).
//   (ج) assertBalanced وJournalBalance والمصنع واستراتيجية المزامنة تتفق عند
//       الوحدة الصغرى الواحدة بالضبط (كلها ترفض).
//   (هـ) انحدار: القيد المتوازن لا يتغير (المدين = الدائن سطراً سطراً).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart' as fu;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/journal_balance.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/journal_entry_diagnostics.dart';
import 'package:picpos_erp/services/journal_entry_factory.dart' as factory_lib;
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/strategies/journal_sync_strategy.dart';

/// الفروق (بالوحدات الصغرى) التي يجب أن ترفضها كل الحراس.
const _rejectedDeltas = <int>[1, -1, 2, -2, 10, -10, 100];

void main() {
  late AppDatabase db;
  late int cashId;
  late int salesId;
  late int roundingId;

  setUp(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    cashId = (await db.getLeafAccountByPurpose('cash'))!.id;
    salesId = (await db.getLeafAccountByPurpose('sales'))!.id;
    roundingId = (await db.getLeafAccountByPurpose('rounding_difference'))!.id;
    JournalEntryDiagnostics.lastRoundingAdjustment = 0;
  });

  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  Future<int> post(List<JournalLine> lines, {String ref = 'fix_c_probe'}) =>
      db.createJournalEntry(
        description: 'ح-5 (ج)',
        date: DateTime.now(),
        lines: lines,
        referenceType: ref,
      );

  Future<int> countEntries() async =>
      (await db.select(db.journalEntries).get()).length;
  Future<int> countLines() async =>
      (await db.select(db.journalEntryLines).get()).length;

  group('(أ) الكاتب يرفض أي باقٍ ≠ 0', () {
    for (final delta in _rejectedDeltas) {
      test('باقي $delta وحدة صغرى ⇒ رفض + رسالة محفوظة + تشخيص + لا كتابة',
          () async {
        final e0 = await countEntries();
        final l0 = await countLines();
        const base = 100.0;
        final debit = base + fu.FinancialUtils.fromMinorUnits(delta > 0 ? delta : 0);
        final credit = base + fu.FinancialUtils.fromMinorUnits(delta < 0 ? -delta : 0);
        Object? err;
        try {
          await post([
            JournalLine(accountId: cashId, debit: debit),
            JournalLine(accountId: salesId, credit: credit),
          ]);
        } catch (e) {
          err = e;
        }
        expect(err, isNotNull);
        final msg = err.toString();
        // الجزآن العربيان اللذان يصنّف بهما عامل المزامنة الرسالة الميتة.
        expect(msg, contains('خطأ في قيد اليومية'));
        expect(msg, contains('لا يساوي الدائن'));
        // التشخيص: نوع المرجع والباقي بالوحدات الصغرى.
        expect(msg, contains('fix_c_probe'));
        expect(msg, contains('الباقي بالوحدات الصغرى: $delta'));
        // لا قيد نصف محفوظ ولا سطر على فروق التقريب.
        expect(await countEntries(), e0);
        expect(await countLines(), l0);
        final onRounding = (await db.select(db.journalEntryLines).get())
            .where((l) => l.accountId == roundingId);
        expect(onRounding, isEmpty);
        expect(JournalEntryDiagnostics.lastRoundingAdjustment, 0);
      });
    }

    test('قيد مدين 100.001 ودائن 100.000 بنوع مرجع آلي ⇒ رفض والمرجع في الرسالة',
        () async {
      Object? err;
      try {
        await db.createJournalEntry(
          description: 'آلي',
          date: DateTime.now(),
          lines: [
            JournalLine(accountId: cashId, debit: 100.001),
            JournalLine(accountId: salesId, credit: 100.000),
          ],
          referenceType: 'sale',
          referenceId: 987654,
          isAutoPosted: true,
        );
      } catch (e) {
        err = e;
      }
      expect(err.toString(), contains('المرجع: sale'));
      expect(await countEntries(), 0);
    });
  });

  group('(ب)/(هـ) القيد المتوازن تماماً يُقبل ولا يتغير', () {
    final cases = <String, List<double>>{
      'ثلاث خانات': [100.001, 0.333, 1234.567],
      'كسور مقرَّبة سطراً سطراً': [0.3334, 0.3334, 0.3334],
      'ضريبة 16% مشتقة بالطرح': [86.207, 13.793],
    };
    cases.forEach((name, parts) {
      test(name, () async {
        // المدين = مجموع الأجزاء مقرَّبةً سطراً سطراً؛ والدائن = الأجزاء
        // نفسها + طرف مشتق بالطرح (نمط ب-1..ب-4).
        final debitParts = parts.map(fu.FinancialUtils.writerRound).toList();
        final debitMinor = parts.fold<int>(
            0, (s, p) => s + fu.FinancialUtils.writerMinorUnits(p));
        final id = await post([
          for (final p in parts) JournalLine(accountId: cashId, debit: p),
          JournalLine(
            accountId: salesId,
            credit: fu.FinancialUtils.fromMinorUnits(debitMinor),
          ),
        ]);
        final lines = await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(id)))
            .get();
        final d = lines.fold<int>(
            0, (s, l) => s + fu.FinancialUtils.toMinorUnits(l.debit));
        final c = lines.fold<int>(
            0, (s, l) => s + fu.FinancialUtils.toMinorUnits(l.credit));
        expect(d, c);
        expect(d, debitMinor);
        expect(lines.where((l) => l.accountId == roundingId), isEmpty);
        expect(lines.length, parts.length + 1, reason: 'لا سطر إضافي');
        expect(debitParts.length, parts.length);
      });
    });
  });

  group('(ج) الحراس الأربعة تتفق عند الوحدة الصغرى الواحدة', () {
    test('assertBalanced + JournalBalance: الصفر يمرّ وكل فرق آخر يُرفض', () {
      fu.FinancialUtils.assertBalanced(500.5, 500.5);
      expect(const JournalBalance(debit: 500.5, credit: 500.5).isBalanced,
          isTrue);
      for (final delta in _rejectedDeltas) {
        final d = 500.0 + fu.FinancialUtils.fromMinorUnits(delta.abs());
        expect(() => fu.FinancialUtils.assertBalanced(d, 500.0),
            throwsA(isA<fu.UnbalancedJournalException>()),
            reason: 'assertBalanced يقبل $delta');
        expect(() => fu.FinancialUtils.assertBalanced(500.0, d),
            throwsA(isA<fu.UnbalancedJournalException>()));
        expect(JournalBalance(debit: d, credit: 500.0).isBalanced, isFalse,
            reason: 'JournalBalance يقبل $delta');
        expect(JournalBalance(debit: 500.0, credit: d).isBalanced, isFalse);
      }
    });

    test('المصنع: يرفض وحدة صغرى واحدة (مشتريات: مجموع التقريب ≠ تقريب المجموع)',
        () async {
      final repo = _Repo();
      final f = factory_lib.JournalEntryFactory(
        repo,
        _Parties(),
        _Treasury(),
        _Products(),
        _Inventory(),
        _Audit(),
      );
      // (مخزون + ضريبة) 100.0008 تُقرَّب فاتورةً إلى 100.001 فيمرّ فحص الاتساق،
      // لكن الكاتب يقرّب كل سطر على حدة: 100.0004→100.000 و0.0004→0.000 ⇒ −1.
      for (final c in <({double sub, double tax, double paid})>[
        (sub: 100.0004, tax: 0.0004, paid: 100.001),
        (sub: 50.0004, tax: 0.0004, paid: 50.001),
        (sub: 1234.5674, tax: 0.0004, paid: 1234.568),
      ]) {
        await expectLater(
          f.generatePurchaseAccountingEntry(
            invoiceId: 1,
            subtotal: c.sub,
            tax: c.tax,
            total: c.paid,
            paid: c.paid,
            remaining: 0,
            notes: null,
          ),
          throwsA(isA<factory_lib.UnbalancedJournalException>()),
          reason: 'المصنع قبل ${c.sub} + ${c.tax}',
        );
      }
      expect(repo.captured, isEmpty, reason: 'لا شيء وصل الكاتب');
      // وبالتوازن التام يمرّ إلى الكاتب.
      await f.generatePurchaseAccountingEntry(
        invoiceId: 2,
        subtotal: 100.001,
        tax: 0,
        total: 100.001,
        paid: 100.001,
        remaining: 0,
        notes: null,
      );
      expect(repo.captured, hasLength(1));
    });

    test('المصنع يقرّب كل سطر كالكاتب تماماً (لا toMinorUnits الخام)', () async {
      // 0.1025: الكاتب يقرّب السطر إلى 0.102 (toStringAsFixed) بينما
      // toMinorUnits الخام يعطي 103. الدائن 0.103 (round) ⇒ الكاتب يرى −1.
      final repo = _Repo();
      final f = factory_lib.JournalEntryFactory(
        repo,
        _Parties(),
        _Treasury(),
        _Products(),
        _Inventory(),
        _Audit(),
      );
      for (final c in <({double sub, double paid})>[
        (sub: 0.1025, paid: 0.103),
        (sub: 0.1035, paid: 0.104),
        (sub: 0.1175, paid: 0.118),
      ]) {
        // الكاتب نفسه يرفضه (مرجع المقارنة):
        expect(
          fu.FinancialUtils.writerMinorUnits(c.sub) !=
              fu.FinancialUtils.toMinorUnits(c.sub),
          isTrue,
          reason: 'التجهيزة لا تصف فرق التقريب',
        );
        await expectLater(
          f.generatePurchaseAccountingEntry(
            invoiceId: 3,
            subtotal: c.sub,
            tax: 0,
            total: c.paid,
            paid: c.paid,
            remaining: 0,
            notes: null,
          ),
          throwsA(isA<factory_lib.UnbalancedJournalException>()),
          reason: 'المصنع لم يطابق الكاتب عند ${c.sub}',
        );
      }
      expect(repo.captured, isEmpty);
    });

    test('استثناء المصنع يحمل جزأَي التصنيف الميت ويحتفظ بالتفاصيل', () {
      final msg = factory_lib.UnbalancedJournalException(100.001, 100.0, 'ctx-1')
          .toString();
      expect(msg, contains('خطأ في قيد اليومية'));
      expect(msg, contains('لا يساوي الدائن'));
      expect(msg, contains('القيد غير متوازن'));
      expect(msg, contains('ctx-1'));
      expect(msg, contains('100.001'));
      expect(msg, contains('100.0'));
      expect(msg, contains('فرق'));
    });

    test('استراتيجية المزامنة: قيد وارد بفرق وحدة صغرى لا يُكتب ويُسجَّل نزاعاً',
        () async {
      final strat = JournalSyncStrategy(db);
      var nextId = 9100;
      Future<bool> inbound(double debit, double credit) async {
        final id = nextId++;
        await strat.syncFromJson({
          'journals': [
            {
              'id': id,
              'entryNumber': 'FIXC-$id',
              'entryDate': DateTime.now().toIso8601String(),
              'lines': [
                {'id': id * 10 + 1, 'accountId': cashId, 'debit': debit, 'credit': 0.0},
                {'id': id * 10 + 2, 'accountId': salesId, 'debit': 0.0, 'credit': credit},
              ],
            },
          ],
        });
        return (await (db.select(db.journalEntries)
                  ..where((e) => e.id.equals(id)))
                .getSingleOrNull()) !=
            null;
      }

      expect(await inbound(250.5, 250.5), isTrue, reason: 'المتوازن يُكتب');
      for (final delta in _rejectedDeltas) {
        final d = 100.0 + fu.FinancialUtils.fromMinorUnits(delta.abs());
        expect(await inbound(d, 100.0), isFalse,
            reason: 'المزامنة قبلت فرق $delta');
        expect(await inbound(100.0, d), isFalse);
      }
      final conflicts = await db.select(db.syncConflictLog).get();
      expect(conflicts.length, _rejectedDeltas.length * 2);
    });
  });
}

class _Parties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Treasury implements ITreasuryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Products implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Inventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Audit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Repo implements IAccountingRepository {
  final captured = <List<JournalLine>>[];

  Account _acc(int id) => Account(
        id: id,
        code: '$id',
        name: 'حساب $id',
        accountType: 'asset',
        accountNature: 'debit',
        normalBalance: 'debit',
        level: 1,
        balance: 0,
        isSystem: false,
        isActive: true,
        isHiddenFromEntries: false,
        rowVersion: 0,
      );

  static const _ids = {'inventory': 7, 'input_vat': 8, 'cash': 1, 'bank': 2};

  @override
  Future<Account?> getAccountByPurpose(String purpose, {int? costCenterId}) async =>
      _ids.containsKey(purpose) ? _acc(_ids[purpose]!) : null;

  @override
  Future<Account?> getLeafAccountByPurpose(String purpose,
          {int? costCenterId}) async =>
      getAccountByPurpose(purpose);

  @override
  Future<int> createJournalEntry({
    required String description,
    required DateTime date,
    required List<JournalLine> lines,
    String? referenceType,
    int? referenceId,
    bool isAutoPosted = false,
    int? costCenterId,
    int? branchId,
    bool asDraft = false,
    int? createdBy,
    String? reference,
  }) async {
    captured.add(lines);
    return captured.length;
  }

  @override
  Future<FiscalYearData?> getFiscalYearByDate(DateTime date) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
