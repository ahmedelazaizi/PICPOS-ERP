// سقف الصفحات في سحب الدلتا: جدول أكبر من السقف يكتمل على دورات. بعد الترقية تُفتح
// العلامات (`DeltaPullSchemaFollow`) فيُسحب الجدول كله؛ ولو بقيت العلامة مكانها
// عند السقف لأعادت كل دورة الصفحات نفسها ولم يصل الباقي أبداً.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  for (final sameSecond in [false, true]) {
  test('عند السقف تُستأنف الدورة التالية من آخر صف مطبَّق حتى يكتمل الجدول'
      '${sameSecond ? '، وكل الصفوف بختم واحد (ر1)' : ''}', () async {
    HttpOverrides.global = null;
    DiagnosticLogger.enableTestMode();
    final rows = [
      for (var i = 1; i <= 5; i++)
        {
          'id': 9000 + i,
          'name': 'وحدة $i',
          'symbol': 'u$i',
          'last_modified_at': sameSecond ? 20 : i * 10,
        },
    ];
    // رئيسي بصفحة من صفين، بالمؤشر والعلامة كالمسار الحقيقي.
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      final q = req.uri.queryParameters;
      final since = int.tryParse(q['since'] ?? '') ?? 0;
      final after = int.tryParse(q['cursorId'] ?? '') ?? 0;
      final left = rows
          .where((r) =>
              (r['last_modified_at']! as int) >= since &&
              (r['id']! as int) > after)
          .toList();
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'rows': left.take(2).toList(),
        'hasMore': left.length > 2,
        'serverTime': 5000,
      }));
      await req.response.close();
    });
    final db = AppDatabase.forTesting();
    addTearDown(() async {
      DeltaPullService.maxPagesForTest = null;
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      await server.close(force: true);
      await db.close();
    });
    NetworkService.instance
      ..debugSetModeForTests(NetworkMode.client)
      ..setServerAddress('127.0.0.1', port: server.port);
    DeltaPullService.instance.initialize(db);
    DeltaPullService.maxPagesForTest = 1;

    final marks = <String?>[];
    for (var cycle = 0; cycle < 4; cycle++) {
      await DeltaPullService.instance.pullTable('units');
      marks.add(await db.getSettingValue('_watermark__units'));
    }

    // العلامة عند السقف: الوقت والمعرّف. بالوقت وحده يعود السحب إلى أول صف
    // يحمل الختم نفسه، فلا يصل ما فوق السقف أبداً.
    expect(marks.take(3), sameSecond
        ? ['20:9002', '20:9004', '5000']
        : ['20:9002', '40:9004', '5000']);
    final got = await db
        .customSelect('SELECT id FROM units WHERE id > 9000 ORDER BY id')
        .get();
    expect([for (final r in got) r.data['id']], [9001, 9002, 9003, 9004, 9005]);
  });
  }
}