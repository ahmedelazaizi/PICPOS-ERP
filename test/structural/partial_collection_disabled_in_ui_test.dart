// قرار المحاسب 2026-11-28 م3 (وقرار الإدارة «لا بناء أو تفعيل»): لا تحصيل جزئي
// للشيك؛ يُحصَّل بكامل قيمته. كان هذا الحارس يثبت **رفضَ** التحصيل الجزئي وغيابَ
// الزر (P4-ب1أ، قرار المالك 2026-11-27 «معطَّل مؤقتاً حتى 202»)؛ صار يثبت
// **غيابَه كلياً**: لا زر ولا حوار ولا دالة (DAO/مستودع/حالة استعمال/عميل/خادم)
// ولا مسار مضيف ولا مفتاح تفعيل. (قلبٌ منطقي لا إضعاف: كل ما كان يُثبَت رفضُه
// صار يُثبَت أنه لم يعد موجوداً.)
//
// ما يبقى عمداً: الحالة التاريخية `partial_collected` للعرض، ونوع المرجع
// `partial_collection` في فهرس منع تكرار القيود (لقيود قديمة)، ولا يُمسّ صف قديم.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final forbidden = RegExp(
    r'partialCollect|PartialCollect|partial-collect|partial_collection_(disabled|dialog)|'
    r'_cpPartialCollection|kPartialCollection|partial_collect(?![a-z_])',
  );

  Iterable<File> libFiles() => Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));

  test('لا أثر للتحصيل الجزئي في lib/ (دالة/زر/حوار/مسار/مفتاح) إلا رفض الصف القديم', () {
    // الاستثناء الوحيد: فرع الرفض النهائي لعملية `partial_collect` القديمة في
    // الصندوق الصادر لعميل 200 قديم (انظر الاختبار التالي).
    const allowed = 'lib/services/offline_sync_worker/offline_sync_worker_replay_finance.dart';
    final hits = <String>[];
    for (final f in libFiles()) {
      final p = f.path.replaceAll('\\', '/');
      if (p == allowed) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (forbidden.hasMatch(lines[i])) hits.add('$p:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(hits, isEmpty, reason: 'التحصيل الجزئي محذوف نهائياً (قرار المحاسب م3):\n${hits.join('\n')}');
  });

  test('ملف الحوار محذوف، وشاشة الأوراق لا تستورده ولا تستدعيه', () {
    expect(
        File('lib/presentation/screens/commercial_papers/widgets/partial_collection_dialog.dart')
            .existsSync(),
        isFalse);
    final src = File('lib/presentation/screens/commercial_papers_screen.dart')
        .readAsStringSync();
    expect(src.contains('PartialCollection'), isFalse);
    expect(src.contains('partial_collection'), isFalse);
  });

  test('لا مسار مضيف لـ partial-collect: لا في الموجِّه ولا في golden المسارات', () {
    final routes = File('lib/services/api/routes/api_routes_write.dart').readAsStringSync();
    expect(routes.contains('partial-collect'), isFalse);
    expect(File('test/golden/api_routes.txt').readAsStringSync().contains('partial-collect'), isFalse);
  });

  test('صف قديم partial_collect في الصندوق الصادر: رفض نهائي فوري (dead-letter) لا نجاح صامت ولا إعادة محاولة', () {
    final replay = File('lib/services/offline_sync_worker/offline_sync_worker_replay_finance.dart')
        .readAsStringSync();
    final i = replay.indexOf("operation == 'partial_collect'");
    expect(i, greaterThan(0));
    final end = replay.indexOf('} else if', i);
    final branch = replay.substring(i, end);
    expect(branch.contains('throw StateError('), isTrue);
    expect(branch.contains('لا يوجد تحصيل جزئي للشيك'), isTrue);
    expect(branch.contains('proxy.'), isFalse, reason: 'لا استدعاء للخادم');
    final drain = File('lib/services/offline_sync_worker/offline_sync_worker_drain.dart')
        .readAsStringSync();
    expect(drain.contains("errorStr.contains('لا يوجد تحصيل جزئي للشيك')"), isTrue,
        reason: 'الرسالة مُدرجة في isPermanentError ⇒ dead-letter فوراً');
  });

  test('الحالة التاريخية partial_collected تبقى للعرض ولا تُحذف', () {
    final cheques = File('lib/presentation/settings_picpos/screens/cheques_picpos_screen.dart')
        .readAsStringSync();
    expect(cheques.contains("'partial_collected'"), isTrue);
    final sql = File('lib/data/database/database_sql_constants.dart').readAsStringSync();
    expect(sql.contains("'partial_collection'"), isTrue);
  });
}
