// أداة الثوابت المالية (ت-1): الأنواع المشتركة. Dart خالص بلا Flutter كي يعمل تحت `dart run`.

/// قاعدةٌ تُقرأ فقط. المنفّذون: sqlite3 وPostgreSQL (`cert_sources.dart`) وdrift (`cert_drift_db.dart`).
abstract interface class CertDb {
  bool get isPostgres;

  /// وصفٌ للسجلّ بلا أي سرّ (لا كلمة مرور ولا مفتاح).
  String get label;

  Future<List<Map<String, Object?>>> select(String sql);

  Future<void> close();
}

enum CertStatus {
  passed('ناجح'),
  violated('مخالف'),

  /// تعذّر فحصه كله أو بعضه: لا يُحسب ناجحاً.
  unchecked('لم يُفحص'),

  /// يحتاج مدخلاً ثانياً (C18 ملف الفرعي، C24 لقطة قبلية): لا يُحسب ناجحاً هنا.
  needsInput('يلزمه مدخل ثانٍ');

  const CertStatus(this.arabic);
  final String arabic;
}

/// صفٌّ واحد مخالف. [key] ثابتٌ يصلح لملف الاستثناءات: `C04a:account=1111`.
class CertViolation {
  const CertViolation(this.part, this.title, this.row, {this.waiver});

  final String part;
  final String title;
  final Map<String, Object?> row;

  /// سبب الاستثناء إن كان مستثنى باسمه؛ يبقى معروضاً ولا يُخفى.
  final String? waiver;

  String get id => part.substring(0, 3);
  String get key => '$part:${row['k']}';

  Map<String, Object?> toJson() => {
        'part': part,
        'key': key,
        'title': title,
        'row': row,
        if (waiver != null) 'waiver': waiver,
      };

  @override
  String toString() {
    final cells = [
      for (final e in row.entries)
        if (e.key != 'k') '${e.key}=${formatCertValue(e.value)}',
    ].join('  ');
    return '$key  $cells${waiver == null ? '' : '  [مستثنى: $waiver]'}';
  }
}

/// العشريّ بأربع خانات: يُظهر الفلس، ويُظهر ذيلاً أصغر منه إن وُجد.
String formatCertValue(Object? v) => v is double ? v.toStringAsFixed(4) : '$v';

class CertResult {
  CertResult(this.id, this.title, this.status,
      {this.violations = const [], this.notes = const [], this.drill = const []});

  final String id;
  final String title;
  final CertStatus status;

  /// كل المخالفات، ومنها المستثنى باسمه.
  final List<CertViolation> violations;

  /// لماذا لم يُفحص (كله أو بعضه).
  final List<String> notes;

  /// أرقامٌ تفصيلية تساعد على تحديد المصدر؛ لا تُجمع إلا عند المخالفة.
  final List<Map<String, Object?>> drill;

  Iterable<CertViolation> get open => violations.where((v) => v.waiver == null);

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'status': status.name,
        'violations': [for (final v in violations) v.toJson()],
        if (notes.isNotEmpty) 'notes': notes,
        if (drill.isNotEmpty) 'drill': drill,
      };
}

class CertReport {
  CertReport(this.label, this.results, {this.unusedWaivers = const []});

  final String label;
  final List<CertResult> results;

  /// استثناءاتٌ لم تطابق شيئاً: زال سببها فتُحذف من الملف.
  final List<String> unusedWaivers;

  List<CertViolation> get violations => [for (final r in results) ...r.open];
  List<CertResult> get unchecked =>
      [for (final r in results) if (r.status == CertStatus.unchecked) r];

  CertResult operator [](String id) => results.firstWhere((r) => r.id == id);

  /// 0 لا مخالفة، 1 مخالفة، 2 تعذّر فحص ثابت أو بعضه.
  int get exitCode => violations.isNotEmpty ? 1 : (unchecked.isNotEmpty ? 2 : 0);

  Map<String, Object?> toJson() => {
        'label': label,
        'exit_code': exitCode,
        'results': [for (final r in results) r.toJson()],
        if (unusedWaivers.isNotEmpty) 'unused_waivers': unusedWaivers,
      };

  String render({int examples = 10}) {
    final b = StringBuffer('القاعدة: $label\n');
    for (final r in results) {
      final open = r.open.length;
      final waived = r.violations.length - open;
      b.write('${r.id}  ${r.status.arabic}  ${r.title}');
      if (open > 0) b.write('  — مخالفات: $open');
      if (waived > 0) b.write('  — مستثنى باسمه: $waived');
      b.writeln();
      for (final n in r.notes) {
        b.writeln('      ! $n');
      }
      for (final v in r.violations.take(examples)) {
        b.writeln('      · $v');
      }
      if (r.violations.length > examples) {
        b.writeln('      … و${r.violations.length - examples} صفاً آخر');
      }
      for (final d in r.drill.take(40)) {
        b.writeln('        ${d.entries.map((e) => '${e.key}=${formatCertValue(e.value)}').join('  ')}');
      }
    }
    for (final w in unusedWaivers) {
      b.writeln('استثناء بلا مخالفة تقابله، احذفه: $w');
    }
    int count(CertStatus s) => results.where((r) => r.status == s).length;
    b.write('الخلاصة: ناجح ${count(CertStatus.passed)}'
        ' · مخالف ${count(CertStatus.violated)}'
        ' · لم يُفحص ${count(CertStatus.unchecked)}'
        ' · يلزمه مدخل ثانٍ ${count(CertStatus.needsInput)}');
    return b.toString();
  }
}
