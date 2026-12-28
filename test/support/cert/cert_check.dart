// أداة الثوابت المالية (ت-1): التشغيل. `certify` بعد كل خطوة في اختبارات `test/cert/`،
// و`certifyReport` لسطر الأوامر (`tool/qa/certify_db.dart`).
import 'cert_db.dart';
import 'cert_queries.dart';

/// مخالفات مثبتة قائمة في المنتج: المفتاح ← وصفها. موضع واحد تستثنيه اختبارات `test/cert/` منه،
/// وتثبت كلَّ مدخل حالةٌ في مجموعة «مخالفات قائمة» فلا يبقى بعد إصلاحه.
const Map<String, String> kKnownProductFindings = {
  'C17a:pending/purchase_invoices':
      'createPurchaseInvoice تكتب صفاً في sync_outbox على الرئيسي والمستقل ولا مستقبِل له',
};

/// ثابتٌ تعذّر فحصه لا يُحسب ناجحاً: `certify` ترمي بدل أن تعيد قائمة فارغة.
class CertUncheckedException implements Exception {
  CertUncheckedException(this.results);
  final List<CertResult> results;

  @override
  String toString() => 'لم تُفحص: ${[for (final r in results) '${r.id} (${r.notes.join('؛ ')})'].join('، ')}';
}

/// المخالفات غير المستثناة. [allow] مفاتيح بأسمائها (`C17a:pending/purchase_invoices`)، لا سماحية.
/// [only] يحصر الفحص بثوابت بعينها (قاعدة جهاز فرعي مثلاً لا قيود فيها).
Future<List<CertViolation>> certify(CertDb db, {Set<String> allow = const {}, Set<String>? only}) async {
  final report = await certifyReport(db, waivers: {for (final k in allow) k: 'allow'}, only: only);
  if (report.unchecked.isNotEmpty) throw CertUncheckedException(report.unchecked);
  return report.violations;
}

/// [waivers]: المفتاح ← سببه.
Future<CertReport> certifyReport(CertDb db, {Map<String, String> waivers = const {}, Set<String>? only}) async {
  final unknown = only?.difference(kCertTitles.keys.toSet()) ?? const {};
  if (unknown.isNotEmpty) throw FormatException('ثوابت غير معروفة: ${unknown.join(', ')}');

  final byId = <String, List<CertQuery>>{};
  for (final q in certQueries(pg: db.isPostgres)) {
    byId.putIfAbsent(q.id, () => []).add(q);
  }
  final used = <String>{};
  final results = <CertResult>[];
  for (final MapEntry(key: id, value: title) in kCertTitles.entries) {
    if (only != null && !only.contains(id)) continue;
    final queries = byId[id];
    results.add(queries == null
        ? CertResult(id, title, CertStatus.needsInput, notes: [kCertComparative[id]!])
        : await _check(db, id, title, queries, waivers, used));
  }
  return CertReport(db.label, results,
      unusedWaivers: only != null ? const [] : [for (final k in waivers.keys) if (!used.contains(k)) k]);
}

Future<CertResult> _check(CertDb db, String id, String title, List<CertQuery> queries,
    Map<String, String> waivers, Set<String> used) async {
  final violations = <CertViolation>[];
  final notes = <String>[];
  final drill = <Map<String, Object?>>[];
  for (final q in queries) {
    final List<CertViolation> found;
    try {
      found = [
        for (final row in await db.select(q.sql)) _violation(q, row, waivers),
      ];
    } catch (e) {
      // جدول أو عمود غائب، أو خطأ محرك: يُعلن ولا يمر صامتاً.
      notes.add('${q.part}: ${'$e'.split('\n').first}');
      continue;
    }
    used.addAll([for (final v in found) if (v.waiver != null) v.key]);
    if (q.coverage) {
      notes.addAll([for (final v in found) if (v.waiver == null) '${q.title}: $v']);
      continue;
    }
    violations.addAll(found);
    if (q.drill != null && found.any((v) => v.waiver == null)) drill.addAll(await db.select(q.drill!));
  }
  final status = violations.any((v) => v.waiver == null)
      ? CertStatus.violated
      : (notes.isNotEmpty ? CertStatus.unchecked : CertStatus.passed);
  return CertResult(id, title, status, violations: violations, notes: notes, drill: drill);
}

CertViolation _violation(CertQuery q, Map<String, Object?> row, Map<String, String> waivers) {
  final v = CertViolation(q.part, q.title, row);
  final reason = waivers[v.key];
  return reason == null ? v : CertViolation(q.part, q.title, row, waiver: reason);
}

/// ملف الاستثناءات: سطرٌ لكل مفتاح `المفتاح | السبب`. سطر بلا سبب خطأ، و`#` تعليق.
Map<String, String> parseWaivers(String content) {
  final out = <String, String>{};
  for (final raw in content.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final bar = line.indexOf(' | ');
    final reason = bar < 0 ? '' : line.substring(bar + 3).trim();
    if (reason.isEmpty) throw FormatException('استثناء بلا سبب: $line');
    out[line.substring(0, bar).trim()] = reason;
  }
  return out;
}
