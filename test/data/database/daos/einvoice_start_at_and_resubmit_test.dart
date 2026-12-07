// عيبان في وضع التفعيل (دراسة الفوترة §1-ج / §5-ب):
//
// (ب) أوّلُ تفعيلٍ كان يُرسل **كلَّ الفواتير التاريخيّة**: المكنسةُ بلا تاريخ
//     بدء. الآن `einvoice_start_at` يُمرَّر `notBefore` فلا يُلتقَط ما سبقه (ف-9).
// (ج) إعادةُ الإرسال بعد الرفض كانت **تُدرج صفّاً ثانياً** لنفس الفاتورة،
//     فتتعثّر `getSubmissionBySaleId` (‏`getSingleOrNull`) بعدها. الآن تُحدّث
//     الصفَّ القائم.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_original_link.dart';

void main() {
  late AppDatabase db;
  late int whId;

  setUp(() async {
    db = AppDatabase.forTesting();
    final branchId = await db.into(db.branches).insert(
        BranchesCompanion.insert(name: 'ف', globalId: const Value('br-sa')));
    whId = await db.into(db.warehouses).insert(WarehousesCompanion.insert(
        name: 'م', branchId: Value(branchId), globalId: const Value('wh-sa')));
  });

  tearDown(() => db.close());

  Future<int> sale(String number, DateTime at,
          {String saleType = 'default', String? notes}) =>
      db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
            invoiceNumber: number,
            warehouseId: whId,
            userId: 1,
            invoiceDate: at,
            total: const Value(100),
            saleType: Value(saleType),
            notes: Value(notes),
          ));

  group('(ب) einvoice_start_at: لا يُرسَل ما سبقه', () {
    test('🔴 المكنسةُ بـ notBefore لا تلتقط التاريخيّ', () async {
      final old = await sale('OLD', DateTime(2026, 11, 30, 23, 59));
      final fresh = await sale('NEW', DateTime(2026, 12, 1, 0, 1));
      final start = DateTime(2026, 12, 1);

      final due =
          await db.findSalesNeedingEInvoiceSubmission(notBefore: start);

      expect(due, [fresh]);
      expect(due, isNot(contains(old)),
          reason: 'أوّلُ تفعيلٍ كان يُرسل كلَّ التاريخ');
    });

    test('بلا notBefore السلوكُ القديم حرفاً (يلتقط الكلّ)', () async {
      final old = await sale('OLD', DateTime(2020, 1, 1));
      final fresh = await sale('NEW', DateTime(2026, 12, 1));

      expect(await db.findSalesNeedingEInvoiceSubmission(), [old, fresh]);
    });

    test('الحدُّ شاملٌ: فاتورةٌ بلحظة البدء نفسِها تُلتقَط', () async {
      final start = DateTime(2026, 12, 1, 9, 0, 0);
      final at = await sale('AT', start);

      expect(await db.findSalesNeedingEInvoiceSubmission(notBefore: start),
          [at]);
    });

    test('🔴 ومرتجعٌ سابقٌ للبدء لا يُلتقَط كإشعار ائتمان', () async {
      // الأصلُ بعد البدء ومقدَّمٌ ومعتمَد؛ والمرتجعُ نفسُه قبل البدء ⇒ يُترك.
      final orig = await sale('O-1', DateTime(2026, 12, 2));
      final sid = await db.createSubmission(saleId: orig, platform: 'eta');
      await db.markSubmissionSuccess(
          submissionId: sid, submissionUuid: 'S', documentUuid: 'DOC');
      final note = buildReturnOriginalLinkNote(orig);
      final early = await sale('R-EARLY', DateTime(2026, 11, 15),
          saleType: 'return', notes: note);
      final late = await sale('R-LATE', DateTime(2026, 12, 3),
          saleType: 'return', notes: note);

      final all = await db.findReturnsNeedingCreditNoteSubmission();
      final after = await db.findReturnsNeedingCreditNoteSubmission(
          notBefore: DateTime(2026, 12, 1));

      expect(all.map((e) => e.returnSaleId), containsAll([early, late]));
      expect(after.map((e) => e.returnSaleId), [late]);
    });
  });

  group('(ج) إعادةُ الإرسال بعد الرفض تُحدّث الصفَّ القائم', () {
    test('🔴 صفٌّ واحدٌ بعد الرفض ثمّ الإعادة، والقراءةُ لا ترمي', () async {
      final saleId = await sale('RS-1', DateTime(2026, 12, 2));

      final first = await db.createSubmission(
          saleId: saleId, platform: 'eta', rawRequest: '{"v":1}');
      await db.markSubmissionFailed(first, 'رُفض');

      final second = await db.createSubmission(
          saleId: saleId, platform: 'eta', rawRequest: '{"v":2}');

      expect(second, first, reason: 'الإعادةُ تُحدّث الصفَّ نفسَه');
      final rows = await (db.select(db.eInvoiceSubmissions)
            ..where((s) => s.saleId.equals(saleId)))
          .get();
      expect(rows, hasLength(1), reason: 'كان صفّاً ثانياً لنفس الفاتورة');
      // القراءةُ التي كانت ترمي «Too many elements».
      final read = await db.getSubmissionBySaleId(saleId);
      expect(read, isNotNull);
      expect(read!.status, 'pending');
      expect(read.errorMessage, isNull);
      expect(read.rawRequest, '{"v":2}');
      expect(read.retryCount, 1, reason: 'عدّادُ المحاولات يبقى');
    });

    test('ويبقى معرّفُ المستند عند الإعادة (نفسُ ID/UUID — الدليل)', () async {
      final saleId = await sale('RS-2', DateTime(2026, 12, 2));
      final id = await db.createSubmission(saleId: saleId, platform: 'eta');
      await db.markSubmissionSuccess(
          submissionId: id, submissionUuid: 'S', documentUuid: 'DOC-1');
      await db.updateSubmissionStatus(id, 'rejected', errorMessage: 'x');

      await db.createSubmission(saleId: saleId, platform: 'eta');

      expect((await db.getSubmissionBySaleId(saleId))!.documentUuid, 'DOC-1');
    });

    test('وحمايةُ التكرار قائمة: مرسَلٌ/مقبولٌ لا يُعاد', () async {
      final saleId = await sale('RS-3', DateTime(2026, 12, 2));
      final id = await db.createSubmission(saleId: saleId, platform: 'eta');
      await db.markSubmissionSuccess(submissionId: id, submissionUuid: 'S');

      expect(
          () => db.createSubmission(saleId: saleId, platform: 'eta'),
          throwsA(isA<Exception>()),
          reason: 'منعُ ازدواج الإرسال لم يُمَسّ');
      expect(
          (await db.select(db.eInvoiceSubmissions).get()).length, 1);
    });
  });
}
