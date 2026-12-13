// H7 (db_corruption_bulk_invoices.md): هاتف يعيد إرسال الفاتورة نفسها (بالـ globalId نفسه) بينما
// الأولى لم تنتهِ بعد — وهذا بالضبط ما يحدث حين تتجاوز الأولى مهلة العميل (30s) تحت فاتورة كبيرة.
// فحص التكرار في `postSale` يجري **قبل** المعاملة، فيمرّ الطلبان معاً؛ والفهرس الفريد
// `sales_invoices.global_id` يمنع التكرار الفعلي، لكن الثاني كان يرجع **500 sale_failed**
// (SqliteException 2067) رغم أن الفاتورة محفوظة، فيعرض الهاتف فشلاً كاذباً.
// المطلوب: الطلب الثاني يرجع نجاحاً بـ`duplicate: true` ونفس serverId (كما في الإعادة المتأخرة).
// القياس: .agents/qa/bulk_load_results_round2.md قسم «د» (28 من 28 إعادة متزامنة ⇒ 500).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../../tool/qa/bulk_support.dart';

void main() {
  setUp(DiagnosticLogger.enableTestMode);

  test('طلبان متزامنان بنفس globalId: الثاني duplicate لا 500 ولا تكرار', () async {
    final tmp = Directory.systemTemp.createTempSync('picpos_resend_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final world = await BulkWorld.open(File('${tmp.path}${Platform.pathSeparator}app.db'), products: 5);
    await world.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    addTearDown(world.close);

    const gid = 'resend-same-gid-1';
    final a = world.phoneSaleGid(gid, lines: 3);
    final b = world.phoneSaleGid(gid, lines: 3); // الأولى لم تنتهِ بعد
    final ra = await a, rb = await b;

    expect(ra.status, 200, reason: ra.body);
    expect(rb.status, 200, reason: 'الإعادة المتزامنة يجب ألا تفشل: ${rb.body}');
    final ja = jsonDecode(ra.body) as Map<String, dynamic>;
    final jb = jsonDecode(rb.body) as Map<String, dynamic>;
    expect(ja['success'], isTrue);
    expect(jb['success'], isTrue);
    expect(jb['serverId'], ja['serverId'], reason: 'نفس الفاتورة، لا فاتورة ثانية');
    expect([ja['duplicate'] == true, jb['duplicate'] == true].where((x) => x).length, 1,
        reason: 'واحدة أصلية وواحدة duplicate');
    final rows = await world.db
        .customSelect("SELECT COUNT(*) c FROM sales_invoices WHERE global_id = '$gid'")
        .getSingle();
    expect(rows.data['c'], 1);
    // M7: الحادثة تُسجَّل في السجل التشخيصي (كالفحص المسبق).
    expect(DiagnosticLogger.testLog.join('\n'), contains('duplicate-after-race globalId=$gid'));
  });

  test('M7: الـglobalId نفسه بمحتوى مختلف ⇒ 409 globalId_conflict لا نجاح صامت', () async {
    final tmp = Directory.systemTemp.createTempSync('picpos_resend_conflict_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final world = await BulkWorld.open(File('${tmp.path}${Platform.pathSeparator}app.db'), products: 8);
    await world.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    addTearDown(world.close);

    const gid = 'resend-conflict-gid-1';
    final a = world.phoneSaleGid(gid, lines: 3);
    final b = world.phoneSaleGid(gid, lines: 6); // محتوى مختلف (إجمالي وعدد بنود)
    final ra = await a, rb = await b;

    final statuses = [ra.status, rb.status]..sort();
    expect(statuses, [200, 409], reason: 'a=${ra.status} ${ra.body}\nb=${rb.status} ${rb.body}');
    final loser = ra.status == 409 ? ra : rb;
    final j = jsonDecode(loser.body) as Map<String, dynamic>;
    expect(j['code'], 'globalId_conflict');
    expect(j['success'], isFalse);
    final log = DiagnosticLogger.testLog.join('\n');
    expect(log, contains('globalId_conflict'));
    final rows = await world.db
        .customSelect("SELECT COUNT(*) c FROM sales_invoices WHERE global_id = '$gid'")
        .getSingle();
    expect(rows.data['c'], 1, reason: 'لا فاتورة ثانية');
  });
}
