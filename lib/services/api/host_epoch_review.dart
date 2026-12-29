import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import '../sync/host_data_epoch.dart';
import 'api_user_context.dart';

/// خ-1: `POST /api/sync/epoch-review`. جهاز رأى هوية جديدة للرئيسي يسأل أيّ ما
/// أرسله غائب. قراءة فقط: لا شيء يُكتب هنا.
///
/// الطلب: `{clientNow, items: [{ref, globalId?, key?, sentAt}]}` والأوقات ثوانٍ
/// بساعة الجهاز. الردّ: `{dataEpoch, dataPoint, missing: [{ref, age}]}`، و`age`
/// ثوانٍ بين الإرسال ونقطة النسخة (سالبة = أُرسل قبلها). `dataPoint` فارغة:
/// قاعدة أخرى لا نسخة مستعادة.
class HostEpochReview {
  HostEpochReview._();

  static const int maxItems = 500;

  /// جداول المستندات التي يحمل فيها الرئيسي `global_id` الجهاز نفسه.
  static const List<String> documentTables = [
    'sales_invoices',
    'purchase_invoices',
    'purchase_returns',
    'safe_transactions',
    'payments',
    'journal_entries',
    'stock_movements',
    'inventory_bonds',
    'commercial_papers',
    'parties',
    'products',
    'shifts',
    'quotations',
    'sales_orders',
    'purchase_orders',
  ];

  static Future<Response> handle(Request request, AppDatabase db) async {
    if (ApiUserCtx.userIdOf(request) == null) {
      return _json(401, {'error': 'A signed-in user is required'});
    }
    final Map<String, dynamic> body;
    final List<Map<String, dynamic>> items;
    try {
      body = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      items = (body['items'] as List).cast<Map<String, dynamic>>().toList();
    } catch (_) {
      return _json(400, {'error': 'Invalid request body'});
    }
    if (items.length > maxItems) {
      return _json(400, {'error': 'Too many items'});
    }
    final epoch = await HostDataEpoch.current(db);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // ساعة الجهاز قد تسبق أو تتأخر: يُقاس الفرق الآن ويُطبَّق على وقت الإرسال.
    final skew = now - ((body['clientNow'] as num?)?.toInt() ?? now);
    final present = await _present(db, {
      for (final i in items)
        if (i['globalId'] case final String g when g.isNotEmpty) g,
    });
    final answered = await _answered(db, {
      for (final i in items)
        if (i['key'] case final String k when k.isNotEmpty) k,
    });
    final point = epoch.dataPoint ?? 0;
    return _json(200, {
      'dataEpoch': epoch.id,
      'dataPoint': epoch.dataPoint,
      'missing': [
        for (final i in items)
          if (!present.contains(i['globalId']) && !answered.contains(i['key']))
            {
              'ref': i['ref'],
              'age': ((i['sentAt'] as num?)?.toInt() ?? 0) + skew - point,
            },
      ],
    });
  }

  static Future<Set<String>> _present(AppDatabase db, Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final marks = List.filled(ids.length, '?').join(',');
    final found = <String>{};
    for (final table in documentTables) {
      final rows = await db.customSelect(
        'SELECT global_id FROM $table WHERE global_id IN ($marks)',
        variables: [for (final id in ids) Variable.withString(id)],
      ).get();
      found.addAll(rows.map((r) => r.read<String>('global_id')));
    }
    return found;
  }

  /// مفاتيح طلبات أتمّها الرئيسي والبيانات المستعادة تذكرها.
  static Future<Set<String>> _answered(AppDatabase db, Set<String> keys) async {
    if (keys.isEmpty) return const {};
    final q = db.selectOnly(db.processedMessages)
      ..addColumns([db.processedMessages.idempotencyKey])
      ..where(db.processedMessages.idempotencyKey.isIn(keys));
    return {
      for (final r in await q.get()) r.read(db.processedMessages.idempotencyKey)!,
    };
  }

  static Response _json(int status, Map<String, dynamic> body) => Response(
        status,
        body: jsonEncode(body),
        headers: const {'content-type': 'application/json'},
      );
}
