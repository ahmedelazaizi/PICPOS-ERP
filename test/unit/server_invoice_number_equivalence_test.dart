// تكافؤ resolveServerInvoiceNumber: النسخة الجديدة (مساواة مفهرسة + مسح عمود واحد عند التصادم فقط)
// تعطي نتيجة النسخة القديمة (تحميل كل صفوف البادئة) بالضبط على بيانات متنوعة.
import 'dart:math';

import 'package:drift/drift.dart' as drift;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/server_invoice_number.dart';

/// نسخة مرجعية حرفية من المنطق القديم (قبل الإصلاح).
Future<String?> _legacy(AppDatabase db,
    {required String? desired, required String? globalId}) async {
  if (desired == null || desired.isEmpty) return desired;
  final parts = splitInvoiceNumber(desired);
  if (parts == null) return desired;
  final rows = await (db.select(db.salesInvoices)
        ..where((s) => s.invoiceNumber.like('${parts.prefix}%')))
      .get();
  var max = parts.tail;
  var taken = false;
  for (final r in rows) {
    final p = splitInvoiceNumber(r.invoiceNumber);
    if (p == null || p.prefix != parts.prefix) continue;
    if (p.tail > max) max = p.tail;
    if (r.invoiceNumber == desired && r.globalId != globalId) taken = true;
  }
  if (!taken) return desired;
  return '${parts.prefix}${max + 1}';
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  Future<void> seed(String number, String? gid, {bool deleted = false}) =>
      db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
            invoiceNumber: number,
            warehouseId: 1,
            userId: 1,
            invoiceDate: DateTime(2026, 3, 5),
            globalId: drift.Value(gid),
            isDeleted: drift.Value(deleted),
          ));

  Future<void> expectSame(String? desired, String? gid) async {
    final a = await _legacy(db, desired: desired, globalId: gid);
    final b = await resolveServerInvoiceNumber(db, desired: desired, globalId: gid);
    expect(b, a, reason: 'desired=$desired gid=$gid');
  }

  test('سيناريوهات مختارة: بادئات متعددة، فجوات، حروف، محذوفة، globalId فارغ', () async {
    await seed('BR-POS-1', 'a');
    await seed('BR-POS-2', 'b');
    await seed('BR-POS-9', 'c'); // فجوة
    await seed('BR-POS-10', 'd'); // ترتيب نصي مختلف عن الرقمي
    await seed('BR-T7-POS-4', 'e');
    await seed('br-pos-50', 'f'); // حروف صغيرة: بادئة مختلفة (LIKE غير حساسة لكن المقارنة نعم)
    await seed('BRXPOS-77', 'g'); // يطابق BR_POS- بـLIKE ولا يطابق البادئة
    await seed('BR-POS-abc', 'h'); // ذيل غير رقمي
    await seed('BR-POS-007', 'i'); // أصفار بادئة
    await seed('BR-POS-3', null); // بلا globalId
    await seed('BR-POS-4', 'j', deleted: true); // محذوفة تُحتسب كما كانت
    await seed('NODASH', 'k');
    await seed('POS-5', 'l');
    for (final d in [
      'BR-POS-1', 'BR-POS-2', 'BR-POS-3', 'BR-POS-4', 'BR-POS-5', 'BR-POS-9',
      'BR-POS-10', 'BR-POS-11', 'BR-POS-007', 'BR-T7-POS-4', 'BR-T7-POS-5',
      'br-pos-50', 'BR-POS-50', 'BR_POS-1', 'POS-5', 'POS-6', 'NODASH', 'X-',
      'X-abc', '', 'ZZ-1',
    ]) {
      for (final g in ['a', 'b', 'zz', null, 'k', 'l']) {
        await expectSame(d, g);
      }
    }
    expect(await resolveServerInvoiceNumber(db, desired: null, globalId: 'a'), isNull);
    // تصادم حقيقي: التالي بعد أعلى ذيل في البادئة نفسها (10 لا 9).
    expect(await resolveServerInvoiceNumber(db, desired: 'BR-POS-1', globalId: 'zz'),
        'BR-POS-11');
  });

  test('عشوائي بذرة ثابتة: 400 مقارنة على بيانات مولّدة', () async {
    final rng = Random(20261122);
    final prefixes = ['A-', 'A-T1-', 'B-POS-', 'b-pos-', 'C_D-', 'CxD-'];
    final used = <String>{};
    for (var i = 0; i < 120; i++) {
      final n = '${prefixes[rng.nextInt(prefixes.length)]}${rng.nextInt(40)}';
      if (!used.add(n)) continue;
      await seed(n, rng.nextInt(5) == 0 ? null : 'g$i', deleted: rng.nextInt(9) == 0);
    }
    for (var i = 0; i < 400; i++) {
      final d = '${prefixes[rng.nextInt(prefixes.length)]}${rng.nextInt(45)}';
      final g = rng.nextInt(6) == 0 ? null : 'g${rng.nextInt(130)}';
      await expectSame(d, g);
    }
  });

  test('المسار الساخن (الرقم حرّ) لا يعتمد على كل فواتير البادئة: مساواة مفهرسة', () async {
    for (var i = 0; i < 300; i++) {
      await seed('P-$i', 'g$i');
    }
    final plan = await db
        .customSelect(
            'EXPLAIN QUERY PLAN SELECT global_id FROM sales_invoices WHERE invoice_number = ?',
            variables: [drift.Variable.withString('P-5')])
        .get();
    final txt = plan.map((r) => r.data['detail']).join(' | ');
    expect(txt, isNot(contains('SCAN sales_invoices')), reason: txt);
    expect(await resolveServerInvoiceNumber(db, desired: 'P-1000', globalId: 'n'), 'P-1000');
  });
}
