// أداة الثوابت المالية (ت-1): حالات الاختبار الذاتي، تُشغَّل كما هي على SQLite وعلى PostgreSQL.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import '../../pg_e2e/pg_world.dart';
import 'cert_check.dart';
import 'cert_compare.dart';
import 'cert_day.dart';
import 'cert_db.dart';
import 'cert_drift_db.dart';
import 'cert_plants.dart';
import 'cert_queries.dart';

/// أرقام لا يعتمد عليها إلا اسم الاختبار وعدده؛ المستندات الحقيقية من [CertDay.targets].
const _anyTargets = PlantTargets(
    saleWithReturn: 0, returnedProduct: 0, returnedTotal: 0, returnedTax: 0, plainSale: 0, plainSaleTotal: 0,
    returnDocument: 0, customer: 0, customerReceipt: 0, shift: 0);

class _Undo implements Exception {}

/// يجري [body] داخل معاملة ثم يلغيها.
Future<T> undone<T>(AppDatabase db, Future<T> Function() body) async {
  late T result;
  try {
    await db.transaction(() async {
      result = await body();
      throw _Undo();
    });
  } on _Undo {
    return result;
  }
}

/// كل جزء من كل ثابت له مخالفة مزروعة: استعلام يُضاف بلا زرع يُسقط هذا الاختبار.
void plantCoverageTest() => test('كل جزء من كل ثابت له مخالفة مزروعة', () {
      final planted = {for (final p in certPlants(_anyTargets)) p.part};
      for (final pg in [false, true]) {
        final parts = {for (final q in certQueries(pg: pg)) q.part};
        expect(parts.difference(planted), isEmpty, reason: 'أجزاء بلا زرع');
        expect(planted.difference(parts), isEmpty, reason: 'زرع لأجزاء غير موجودة');
        expect({for (final p in parts) p.substring(0, 3), ...kCertComparative.keys}, kCertTitles.keys.toSet());
      }
    });

void engineSelfTest(Future<AppDatabase> Function() open) {
  late AppDatabase db;
  late CertDay day;
  late DriftCertDb cert;

  setUpAll(() async {
    db = await open();
    cert = DriftCertDb(db);
    day = await CertDay.run(db);
  });
  tearDownAll(() async {
    day.dispose();
    await db.close();
  });

  Future<double> ledger(String code) async => (((await cert.select('''
SELECT COALESCE(SUM(l.debit - l.credit), 0) AS v FROM journal_entry_lines l
JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id
WHERE e.is_posted AND NOT e.is_deleted AND a.code = '$code' ''')).single['v'])! as num).toDouble();
  Matcher fils(double v) => closeTo(v, 0.0005);

  group('اليوم المصغّر', () {
    test('يمر بلا مخالفة، ولا ثابت بلا فحص', () async {
      final report = await certifyReport(cert, waivers: kKnownProductFindings);
      printOnFailure(report.render(examples: 50));
      expect([for (final v in report.violations) '$v'], isEmpty);
      expect([for (final r in report.unchecked) '${r.id} ${r.notes}'], isEmpty);
      expect(report.unusedWaivers, isEmpty);
      expect({for (final r in report.results) if (r.status == CertStatus.needsInput) r.id}, {'C18', 'C24'});
    });

    test('أرقامه كما حُسبت خارج البرنامج، بالفلس', () async {
      final parties = {for (final p in await db.select(db.parties).get()) p.id: p.balance};
      final shift = await (db.select(db.shifts)..where((s) => s.id.equals(day.shift))).getSingle();
      expect(await ledger('1136'), fils(517.160), reason: 'المخزون');
      expect(await ledger('2121'), fils(-12.480), reason: 'ضريبة المخرجات: 16.000 − 3.520');
      expect(await ledger('1141'), fils(20.160), reason: 'ضريبة المدخلات: 21.120 − 0.960');
      expect(await ledger('4121') + await ledger('4212'), fils(-100.000), reason: 'المبيعات بعد الخصم');
      expect(await ledger('4211'), fils(22.000), reason: 'مردودات المبيعات');
      expect(await ledger('5211'), fils(48.840), reason: 'تكلفة المبيعات: 62.520 − 13.680');
      expect(parties[day.customer], fils(6.400), reason: '58.000 − 11.600 − 40.000');
      expect(parties[day.supplier], fils(136.160), reason: '153.120 − 10.000 − 6.960');
      expect(shift.expectedCash, fils(64.080));
      expect(shift.variance, fils(-0.440));
    });

    test('C10: كشف الحساب ينتهي برصيد البطاقة لكل طرف', () async {
      expect([for (final v in await statementViolations(db)) '$v'], isEmpty);
    });

    test('C22: صافي تقرير المبيعات = الأستاذ', () async {
      final today = DateTime.now();
      expect([for (final v in await salesReportViolations(db, today, today)) '$v'], isEmpty);
    });
  });

  group('مخالفة مزروعة', () {
    final names = certPlants(_anyTargets);
    for (var i = 0; i < names.length; i++) {
      test('${names[i].part} ${names[i].what}', () async {
        final plant = certPlants(day.targets)[i];
        final id = plant.part.substring(0, 3);
        final result = await undone(db, () async {
          for (final sql in plant.script(pg: db.isPostgres)) {
            await db.customStatement(sql);
          }
          return (await certifyReport(cert, only: {id})).results.single;
        });
        final found = [for (final v in result.open) if (v.part == plant.part) v.key];
        if (certQueries(pg: db.isPostgres).firstWhere((q) => q.part == plant.part).coverage) {
          expect(result.status, CertStatus.unchecked, reason: '$found ${result.notes}');
          return;
        }
        expect(found, plant.key == null ? isNotEmpty : contains(plant.key), reason: '${result.notes}');
      });
    }
  });

  group('C24', () {
    test('بيع آجل بلا عميل يُرفض ولا يترك أثراً', () async {
      final before = await takeSnapshot(cert);
      var refused = false;
      try {
        refused = (await day.sell([day.line(day.itemA, 1, 11.600)], 0, method: 'credit')).isFailure;
      } on Exception {
        refused = true;
      }
      expect(refused, isTrue);
      expect([for (final v in compareSnapshots(before, await takeSnapshot(cert))) '$v'], isEmpty);
    });

    test('فلس واحد في أي جدول من اللقطة يُكتشف باسم جدوله', () async {
      final before = await takeSnapshot(cert);
      final after = await undone(db, () async {
        await db.customStatement('UPDATE safes SET balance = balance + 0.001 WHERE id = ${day.till}');
        return takeSnapshot(cert);
      });
      expect([for (final v in compareSnapshots(before, after)) v.key], ['C24a:table=safes']);
    });
  });

  group('مخالفات كشفتها الأداة وأُصلحت', () {
    test('C17: فاتورة الشراء على الرئيسي أو المستقل لا تترك صفاً في الطابور', () async {
      final report = await certifyReport(cert, only: {'C17'});
      expect(report.results.single.status, CertStatus.passed, reason: report.render());
    });

    test('C08: شراء كرتونة 12 حبة بـ10.000 يُدخل 10.000 إلى المخزون وإلى الأستاذ', () async {
      final (before, after, result) = await undone(db, () async {
        final before = await ledger('1136');
        await day.buy([
          PurchaseItemParams(
              productId: day.itemC, quantity: 1, quantityInBase: 12, unitName: 'كرتونة', unitCost: 10.000,
              salePrice: 2.320, taxRate: 0, taxAmount: 0),
        ]);
        return (before, await ledger('1136'), (await certifyReport(cert, only: {'C08'})).results.single);
      });
      expect(after - before, fils(10.000));
      expect(result.status, CertStatus.passed, reason: '${result.violations} ${result.notes}');
    });

    test('C08: لكل مرتجع تالف من الفاتورة نفسها قيد إتلافه', () async {
      final (loss, result) = await undone(db, () async {
        final before = await ledger('6216');
        await db.openShift(day.user, 0);
        await day.returnItem(day.creditSale, day.itemA, 1, damaged: true);
        await day.returnItem(day.creditSale, day.itemA, 1, damaged: true);
        return (await ledger('6216') - before, (await certifyReport(cert, only: {'C08'})).results.single);
      });
      expect(loss, fils(12.480), reason: 'قطعتان بتكلفة 6.240');
      expect(result.status, CertStatus.passed, reason: '${result.violations} ${result.notes}');
    });
  });

  group('مخالفات قائمة في المنتج (إن زالت فانقل حالتها إلى المجموعة السابقة)', () {    test('C08: شراء صنف لا يُتابَع مخزونه يدخل حساب المخزون بلا حركة', () async {
      final result = await undone(db, () async {
        final item = await db.insertProduct(ProductsCompanion.insert(
            code: 'CERT-N', name: 'صنف بلا متابعة', costPrice: const Value(5), trackInventory: const Value(false)));
        await day.buy([
          PurchaseItemParams(productId: item, quantity: 1, unitCost: 5, salePrice: 8, taxRate: 0, taxAmount: 0),
        ]);
        return (await certifyReport(cert, only: {'C08'})).results.single;
      });
      expect(result.open.single.key, 'C08a:inventory', reason: '${result.notes}');
      expect(result.open.single.row['diff'], closeTo(-5.000, 0.0005));
    });
  });
}
