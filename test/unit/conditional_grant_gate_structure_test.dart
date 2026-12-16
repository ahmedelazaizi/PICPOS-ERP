// ص-0: حارسٌ نصّيّ — لا بوّابةَ إجراءٍ على الخادم تفحص `userHasPermission` بلا
// معالجة المنحِ المشروط. يفشل عند ظهور نداءٍ جديدٍ غير مصنَّف، فيُجبَر كاتبُه
// على أن يقرّر: بوّابةُ إجراءٍ (⇒ `userHasUnconditionalPermission`) أم بوّابةُ
// دخولٍ/قراءةٍ (⇒ يُضاف إلى القائمة أدناه بسببه).
//
// يقرأ المصدرَ فقط؛ لا يشغّل شيئاً.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// عدّادُ نداءات `userHasPermission(` (بلا أسطر التعليقات) المسموحة لكل ملف،
/// وسببُ كلٍّ. أيُّ ملفٍّ غير مذكور أو عددٌ مختلف ⇒ فشل.
const _looseAllowed = <String, (int, String)>{
  // بوّابات دخول/قدرات (الواجهة تفتح الشاشة والموافقة عند الفعل):
  'lib/services/api/api_auth_support.dart': (2, 'دخول: جهاز مرآة/كاشير'),
  'lib/services/api/mirror_console_guard.dart': (2, 'دخول: وحدة مرآة'),
  'lib/services/api/m1_wh/wh_http.dart': (1, 'دخول: مرآة المستودع'),
  'lib/services/api/m1_wh/wh_blind.dart': (3, 'قراءة/وضع العدّ الأعمى'),
  'lib/services/api/m1_wh/wh_read_handlers.dart': (1, 'قراءة'),
  'lib/services/api/m1_wh/wh_purchase_invoice_handlers.dart': (2, 'رؤية التكلفة (قراءة)'),
  'lib/services/api/routes/api_get_catalog.dart': (1, 'رؤية التكلفة (قراءة): إخفاء مفتاح costPrice عمّن بلا products_cost_view (CON-U)'),
  'lib/services/api/data/api_data_m1_pos_shifts.dart': (1, 'رؤية تقرير كامل (قراءة)'),
  'lib/services/api/routes/api_routes_m1_pos.dart': (3, 'أعلامُ قدرات للواجهة (قراءة)'),
  'lib/services/api/server_delivery_guard.dart': (1, 'قراءة تعريفات التوصيل (سحب مرجعي)؛ المنح المشروط يفتح القراءة'),
  'lib/services/admin_snapshots/admin_user_mirror.dart': (2, 'مرآة مستخدمين (قراءة)'),
  'lib/services/admin_commands/admin_command_alerts.dart': (1, 'اختيار مستلمي تنبيه'),
  // فرعُ GET في requirePermission نفسها (بوّابة دخول):
  'lib/services/api/api_user_context.dart': (1, 'فرع القراءة GET/HEAD/OPTIONS'),
  // فحوصٌ ثانية داخل الجسم خلف بوّابة requirePermission/runDesk (تُفرَض بوّابتُها
  // مشروطاً؛ وتبقى مفتوحةً لمن مرّ بإثبات). مؤجَّل: انظر permissions_p0_report.md.
  'lib/services/api/m1_wh/wh_count_desk.dart': (1, 'ثانوي خلف runDesk (مؤجَّل)'),
  'lib/services/api/m1_wh/wh_count_service.dart': (1, 'ثانوي: موافق الجرد (مؤجَّل)'),
  'lib/services/api/m1_wh/wh_desk_transfers.dart': (1, 'ثانوي _need خلف runDesk (مؤجَّل)'),
  'lib/services/api/m1_wh/wh_receipts_inbox.dart': (1, 'ثانوي خلف مسار الاستلام (مؤجَّل)'),
  'lib/services/api/routes/api_routes_m1_pos_holds.dart': (1, 'تعليق: إدارة/تثبيت سعر (مؤجَّل)؛ فحصا keepOldPrice صارا صارمَين (DEFECT-306)'),
  // طبقةُ خدمةٍ مشتركةٌ مع الواجهة (الواجهة تعالج cond: بنفسها):
  'lib/services/customer_refund_service.dart': (1, 'خدمة مشتركة'),
  'lib/services/purchase_return_cancel_service.dart': (1, 'خدمة مشتركة'),
  'lib/services/admin/inventory_reclass_gateway.dart': (1, 'خدمة مشتركة'),
  'lib/services/admin_commands/admin_command_executor.dart': (2, 'أوامر إدارة موقَّعة: الدخولُ بالقراءة؛ والتنفيذُ صار بـuserGrantMode (DEFECT-306)'),
};

/// ملفاتٌ يجب أن تستعمل البوّابةَ الصارمة (بوّابة إجراء).
const _strictRequired = <String>[
  'lib/services/api/api_user_context.dart',
  'lib/services/api/api_ui_code_guards.dart',
  'lib/services/api/server_price_discount_guard.dart',
  'lib/services/api/server_return_exchange_guard.dart',
  'lib/services/api/m1_wh/wh_doc_approval.dart',
  'lib/services/api/data/api_data_system.dart',
];

int _code(String path, Pattern p) {
  var n = 0;
  for (final l in File(path).readAsLinesSync()) {
    if (l.trimLeft().startsWith('//')) continue;
    n += p.allMatches(l).length;
  }
  return n;
}

void main() {
  test('كل نداء userHasPermission في lib/services مصنَّف (إجراء ⇒ صارم)', () {
    final re = RegExp(r'\buserHasPermission\(');
    final actual = <String, int>{};
    for (final e in Directory('lib/services').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final rel = e.path.replaceAll('\\', '/');
      final n = _code(e.path, re);
      if (n > 0) actual[rel] = n;
    }
    final problems = <String>[];
    actual.forEach((path, n) {
      final allowed = _looseAllowed[path];
      if (allowed == null) {
        problems.add('$path: $n نداء userHasPermission غير مصنَّف — إن كان بوّابةَ '
            'إجراءٍ فاستعمل userHasUnconditionalPermission، وإلا أضفه للقائمة بسببه');
      } else if (allowed.$1 != n) {
        problems.add('$path: العدد $n ≠ المصنَّف ${allowed.$1}');
      }
    });
    _looseAllowed.forEach((path, v) {
      if (!actual.containsKey(path)) {
        problems.add('$path مصنَّف لكن لا نداءَ فيه الآن — نظِّف القائمة');
      }
    });
    expect(problems, isEmpty, reason: '\n${problems.join('\n')}');
  });

  test('ملفات بوّابات الإجراء تستعمل userHasUnconditionalPermission/userGrantMode', () {
    final missing = [
      for (final p in _strictRequired)
        if (_code(p, RegExp(r'userHasUnconditionalPermission\(|userGrantMode\(')) == 0) p,
    ];
    expect(missing, isEmpty, reason: 'بلا معالجة المشروط: $missing');
  });

  test('requirePermission: الإجراء صارم والقراءةُ فقط تبقى على userHasPermission', () {
    final src = File('lib/services/api/api_user_context.dart').readAsStringSync();
    expect(src, contains("_readMethods = {'GET', 'HEAD', 'OPTIONS'}"));
    final strictAt = src.indexOf('db.userGrantMode(');
    final looseAt = src.indexOf('db.userHasPermission(');
    expect(strictAt, greaterThan(0));
    expect(looseAt, greaterThan(strictAt),
        reason: 'فرع القراءة يأتي بعد فرع الإجراء الصارم');
    expect(src, contains('approval_required'));
  });
}
