// م5: كل فلتر يعرضه تقرير مبيعات يغيّر نتيجته. فلتر يُقبل ثم يُهمل يعطي رقماً
// صحيح الشكل خاطئ المعنى: «نقدي» كان يعرض كل المبيعات.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/reporting/catalog/report_definitions.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import '../helpers/reporting_sales_fixture.dart';

const _datasets = {'sales_documents', 'sales_lines', 'sales_payments'};

/// قيمة مقبولة لا يحملها أي مستند في البيانات: النتيجة يجب أن تفرغ.
const _absent = <String, Object>{
  'payment_method': 'transfer',
  'sale_type': 'لا نوع بهذا الاسم',
  'sales_status': 'booked',
  'delivery_status': 'لا حالة بهذا الاسم',
};

void main() {
  late AppDatabase db;
  late ReportingFixture f;
  final from = DateTime(2026, 12);
  final to = DateTime(2026, 12, 31);

  setUpAll(() async {
    // مركز التكلفة فلترٌ في «الكاملة» وحدها؛ هنا تُفحص الفلاتر كلها.
    EffectiveEdition.debugOverride = 'full';
    db = AppDatabase.forTesting();
    f = ReportingFixture(db);
    await f.seed();
    final wh = await f.warehouse('م', await f.branch('فرع'));
    final at = DateTime(2026, 12, 10, 12);
    final cash = await f.invoice('C-1', wh, at, total: 100);
    await f.invoice('R-1', wh, at, total: 40, paid: 0, method: 'credit');
    await f.invoice('M-1', wh, at,
        total: 30, cash: 10, bank: 20, method: 'multiple');
    final delivery =
        await f.invoice('D-1', wh, at, total: 7, saleType: 'delivery'); // توصيل
    await (db.update(db.salesInvoices)..where((i) => i.id.equals(delivery)))
        .write(const SalesInvoicesCompanion(
            deliveryFee: Value(1), deliveryStatus: Value('delivered')));
    await f.looseReturn(cash, wh, at,
        exTax: 5, tax: 0, cost: 1, quantity: 1);
  });
  tearDownAll(() {
    EffectiveEdition.debugOverride = null;
    return db.close();
  });

  final reports = [
    for (final d in reportDefinitions())
      if (_datasets.contains(d.datasetId)) d,
  ];

  test('مرساة: تقارير المبيعات كلها هنا', () {
    expect(reports.length, greaterThanOrEqualTo(10));
  });

  for (final report in reports) {
    test('${report.id}: كل فلتر معروض يعمل', () async {
      Future<Object> shown([Map<String, Object> filters = const {}]) async {
        final r = await f.run(report.id, from, to,
            filters: filters, allRows: true);
        return '${r.rows}';
      }

      final all = await shown();
      expect(all, isNot('[]'), reason: 'مرساة: للتقرير صفوف');
      final ignored = [
        for (final id in report.filters)
          if (await shown({id: _absent[id] ?? 987654}) == all) id,
      ];
      expect(ignored, isEmpty);
    });
  }

  test('«نقدي» في التفصيلية: ما طريقته نقدي وحده، والمتعدد تحت «متعدد»',
      () async {
    Future<Map<String, Object?>> totals(String method) async {
      final r = await f.run('sales_main', from, to,
          filters: {'payment_method': method}, allRows: true);
      return {
        for (final row in r.rows) '${row['document']}': row['sales_total'],
      };
    }

    expect(await totals('cash'), hasLength(2)); // C-1 وD-1
    expect(await totals('credit'), hasLength(1));
    expect(await totals('multiple'), hasLength(1));
  });
}
