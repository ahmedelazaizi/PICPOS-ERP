// بوابة الإصدار في الخادم المضمَّن: في «لايت» تُرفض مسارات الوحدات الخارجة
// عن الإصدار بـ`403 edition_not_enabled` **حتى لمدير النظام**، وتُجاب جداول
// تلك الوحدات في `sync/pull` بقائمة فارغة ناجحة (لا تسريب لصفوفها).
//
// «المنع الافتراضي والتحقق في الخادم»: القرارُ من `EffectiveEdition`
// (ترخيصٌ موقَّع أو علامةُ البناء) لا من اختيارٍ يكتبه العميل.
//
// ما يبقى مفتوحاً عمداً لأن مسارَ «لايت» يحتاجه (القيودُ التلقائية والمزامنة):
// قراءةُ الحسابات/الربط/السنوات/الفترات/القيود، و`POST /api/journals` للقيود
// التلقائية (المعالجُ يرفض اليدويَّ منها في «لايت»)، و`/api/expenses` و
// `/api/receipts`، وجدولا `employees` (مفتاحٌ أجنبيٌّ للطاولات) و`journal_entries`.
//
// LITE-2a (قرارُ المالك): «التصنيع» و«عروض الأسعار» **غيرُ محجوبَين** في «لايت»
// (المطاعمُ تحتاج التصنيع والسوبرماركت العروض): مساراتُهما وجداولُهما تصل
// للمعالج وتُزامَن كما في «الكاملة».
library;

import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/config/edition_effective_gate.dart';
import '../../core/edition/effective_edition.dart';
import '../../core/edition/license_claims.dart' show kEditionFull;
import '../../data/database/database.dart';

class EditionModule {
  EditionModule._();
  static const accounting = 'accounting';
  static const fixedAssets = 'fixed_assets';
  static const hr = 'hr';
  static const einvoice = 'einvoice';
}

class _Rule {
  const _Rule(this.module, this.prefixes, {this.writesOnly = false});
  final String module;
  final List<String> prefixes;
  final bool writesOnly;
}

const List<_Rule> _kRules = <_Rule>[
  // الإدارةُ المحاسبيّة (الكتابة فقط: القراءةُ تحتاجها مزامنةُ القيود التلقائية).
  _Rule(
      EditionModule.accounting,
      [
        '/api/accounts',
        '/api/cost_centers',
        '/api/account-mappings',
        '/api/commercial-papers',
      ],
      writesOnly: true),
  _Rule(EditionModule.accounting, ['/api/accounting', '/api/vouchers']),
  _Rule(EditionModule.fixedAssets, ['/api/fixed-assets', '/api/op-expenses']),
  _Rule(EditionModule.hr, [
    '/api/hr',
    '/api/employees',
    '/api/payroll',
    '/api/attendance',
    '/api/leaves',
  ]),
  _Rule(EditionModule.einvoice, [
    '/api/einvoice',
    '/api/e-invoice',
    '/api/e-invoices',
  ]),
];

/// وحداتُ «لايت» الممنوعة: **مشتقّةٌ من `_kRules`** (لا قائمة ثانية تنحرف)
/// بترتيب ظهورها فيها وبلا تكرار.
final List<String> kLiteBlockedModules =
    List<String>.unmodifiable(<String>{for (final r in _kRules) r.module});

/// عقدُ الإصدار الذي يُدمَج في استجابات الجلسة: الإصدارُ الفعليُّ من الخادم
/// (لا من الطلب) وقائمةُ الوحدات المحجوبة؛ في «الكاملة» القائمةُ فارغة.
/// الهاتفُ **يُخفي فقط**؛ المنعُ الفعليُّ في `EditionRouteGate`.
Map<String, Object> editionInfoJson() {
  final lite = EffectiveEdition.isLite;
  return <String, Object>{
    'edition_effective': lite ? kEditionLite : kEditionFull,
    'edition_blocked_modules': lite ? kLiteBlockedModules : const <String>[],
  };
}

/// جداولُ `sync/pull` التي تخصّ وحداتٍ خارج «لايت».
const Map<String, String> kLiteBlockedSyncTables = <String, String>{
  // الموارد البشرية (بلا `employees`: مفتاحٌ أجنبيٌّ للطاولات).
  'hr_departments': EditionModule.hr,
  'hr_job_titles': EditionModule.hr,
  'employee_allowances': EditionModule.hr,
  'employee_documents': EditionModule.hr,
  'employee_history': EditionModule.hr,
  'hr_shifts': EditionModule.hr,
  'hr_shift_assignments': EditionModule.hr,
  'hr_public_holidays': EditionModule.hr,
  'hr_leave_types': EditionModule.hr,
  'hr_leave_requests': EditionModule.hr,
  'hr_leave_entitlements': EditionModule.hr,
  'hr_attendance_days': EditionModule.hr,
  'hr_payroll_settings': EditionModule.hr,
  'hr_salary_components': EditionModule.hr,
  'hr_commission_plans': EditionModule.hr,
  'hr_employee_advances': EditionModule.hr,
  'hr_advance_repayments': EditionModule.hr,
  'hr_payroll_adjustments': EditionModule.hr,
  'hr_payroll_runs': EditionModule.hr,
  'hr_payroll_lines': EditionModule.hr,
  'hr_payroll_items': EditionModule.hr,
  // الأصول الثابتة والمصروفات التشغيلية.
  'asset_categories': EditionModule.fixedAssets,
  'fixed_assets': EditionModule.fixedAssets,
  'asset_depreciations': EditionModule.fixedAssets,
  'asset_disposals': EditionModule.fixedAssets,
  'op_expenses': EditionModule.fixedAssets,
  'op_expense_categories': EditionModule.fixedAssets,
  // الفوترة الإلكترونية.
  'e_invoice_submissions': EditionModule.einvoice,
  'e_invoice_status_log': EditionModule.einvoice,
  // المحاسبة (المطابقة البنكية والأوراق التجارية والرقابة).
  'bank_reconciliations': EditionModule.accounting,
  'bank_statement_lines': EditionModule.accounting,
  'commercial_papers': EditionModule.accounting,
  'cheque_books': EditionModule.accounting,
  'sod_conflicts': EditionModule.accounting,
  'sod_violations': EditionModule.accounting,
  'compliance_checks': EditionModule.accounting,
};

const Set<String> _kReadMethods = {'GET', 'HEAD', 'OPTIONS'};

bool _under(String path, String prefix) =>
    path == prefix || path.startsWith('$prefix/');

/// اسمُ الوحدة المحجوبة لـ([method],[path]) في «لايت»، أو `null` إن كان مسموحاً.
String? liteBlockedModule(String method, String path) {
  var p = path;
  if (p.length > 1 && p.endsWith('/')) p = p.substring(0, p.length - 1);
  final isRead = _kReadMethods.contains(method.toUpperCase());
  for (final r in _kRules) {
    if (r.writesOnly && isRead) continue;
    for (final prefix in r.prefixes) {
      if (_under(p, prefix)) return r.module;
    }
  }
  return null;
}

Response editionNotEnabledResponse(String module) => Response(
      403,
      body: jsonEncode({
        'error': 'edition_not_enabled',
        'code': 'edition_not_enabled',
        'module': module,
        'edition': kEditionLite,
      }),
      headers: const {'content-type': 'application/json'},
    );

class EditionRouteGate {
  EditionRouteGate._();

  /// يكتب مرآةَ الإصدار الفعلي على المضيف (تهبط بالمزامنة ولا تصعد).
  static Future<void> recordEffective(AppDatabase db) =>
      db.setSetting(kEditionEffectiveSettingKey, EffectiveEdition.current);

  static Middleware middleware() => (Handler inner) {
        return (Request request) async {
          if (!EffectiveEdition.isLite) return inner(request);
          final path = '/${request.url.path}';
          if (path == '/api/sync/pull') {
            final table = request.url.queryParameters['table'];
            final module = table == null ? null : kLiteBlockedSyncTables[table];
            if (module != null) {
              return Response.ok(
                jsonEncode({
                  'rows': const [],
                  'count': 0,
                  'hasMore': false,
                  'serverTime': DateTime.now().millisecondsSinceEpoch ~/ 1000,
                  'edition_not_enabled': module,
                }),
                headers: const {'content-type': 'application/json'},
              );
            }
            return inner(request);
          }
          final module = liteBlockedModule(request.method, path);
          if (module != null) return editionNotEnabledResponse(module);
          return inner(request);
        };
      };
}
