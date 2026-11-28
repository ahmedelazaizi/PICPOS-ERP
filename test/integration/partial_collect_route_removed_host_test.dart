// قرار المحاسب 2026-11-28 م3: لا تحصيل جزئي للشيك. مسار المضيف
// `POST /api/commercial-papers/<id>/partial-collect` حُذف من الموجِّه، فيعيد 404
// طبيعياً (كان يعيد 409 partial_collection_disabled بعد P4-ب1أ). HTTP حقيقي،
// وورقة قائمة تبقى كما هي (لا تغيير في المبلغ ولا سطر تاريخ). وبقية مسارات
// الأوراق (مثل التجديد) ما تزال موجودة فلا يكون الـ404 لغياب الموجِّه كله.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

void main() {
  late AppDatabase db;
  late HttpServer server;
  late HttpClient client;

  setUp(() async {
    db = AppDatabase.forTesting();
    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      return router.call(request.change(context: {ApiUserCtx.userIdKey: 1}));
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await db.close();
  });

  Future<int> post(String path, Map<String, dynamic> body) async {
    final req = await client.openUrl(
        'POST', Uri.http('127.0.0.1:${server.port}', path));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(json.encode(body)));
    final res = await req.close();
    await res.drain<void>();
    return res.statusCode;
  }

  test('001 partial-collect ⇒ 404 (المسار غير موجود)', () async {
    final s = await post('/api/commercial-papers/1/partial-collect',
        {'amount': 100, 'changedBy': 1});
    expect(s, 404);
  });

  test('002 مسار أوراق قائم (renew) لا يعيد 404 للموجِّه: الحارس يرفض ورقة غير موجودة بغير 404-المسار', () async {
    // ورقة غير موجودة ⇒ فشل أعمال (ليس «مسار مفقود»)؛ يكفي إثبات أن المسار معرَّف:
    final s = await post('/api/commercial-papers/999/renew',
        {'newDueDate': DateTime.now().toIso8601String(), 'changedBy': 1});
    expect(s, isNot(404));
  });
}
