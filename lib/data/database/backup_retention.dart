// سياسة الاحتفاظ الهجينة بالنسخ الاحتياطية المحلية (SQLite) — قرار المالك،
// `.agents/qa/owner_decisions_memo.md` §5. دوالٌّ خالصةٌ بلا `dart:io` فتُختبر مباشرةً.
//
// القواعد (للنسخ العادية):
//  1. أحدث نسخة لكل يوم تقويمي من **آخر [kRetentionDays] أيام فيها نسخ** (لا «من الآن»،
//     كي لا يفقد جهازٌ مطفأٌ أسبوعاً تاريخه).
//  2. أحدث [kRetentionMinRecent] نسخ دائماً مهما كان عمرها.
// الفئة المحمية (ما قبل الترحيل / ما قبل التصفير): لا يطردها التدوير العادي، ولها سقفٌ
// خاصٌّ: أحدث [kRetentionProtectedPerKind] من كل نوع.
//
// الترتيب بالوقت **المخزَّن في الاسم** (لا بوقت تعديل الملف): تغيير ساعة النظام أو نسخ
// الملفات يعبث بوقت التعديل ولا يمسّ الاسم. وقت التعديل احتياطٌ لاسمٍ لا يُقرأ فقط.

const int kRetentionDays = 7;
const int kRetentionMinRecent = 3;
const int kRetentionProtectedPerKind = 3;

/// نوع النسخة. العاديةُ بلا وسمٍ في الاسم (متوافقةٌ مع النسخ القديمة كلها).
enum BackupKind {
  regular(''),
  preMigration('premigration_'),
  preWipe('prewipe_');

  const BackupKind(this.nameTag);

  /// بادئةُ الاسم بعد `<db>_backup_` وقبل الطابع الزمني.
  final String nameTag;

  bool get isProtected => this != BackupKind.regular;
}

/// نسخةٌ مرشَّحةٌ للتقييم. [fileModified] احتياطٌ فقط.
class BackupCandidate {
  const BackupCandidate({
    required this.path,
    required this.kind,
    required this.storedAt,
    required this.tiebreak,
    required this.fileModified,
  });

  final String path;
  final BackupKind kind;

  /// الوقت المحلي المخزَّن في الاسم (أو وقت التعديل إن تعذّرت قراءته).
  final DateTime storedAt;

  /// لاحقة منع التصادم (`-1` ، `-2` …) لنسخٍ في الثانية نفسها.
  final int tiebreak;
  final DateTime fileModified;

  String get dayKey =>
      '${storedAt.year}-${storedAt.month.toString().padLeft(2, '0')}-'
      '${storedAt.day.toString().padLeft(2, '0')}';
}

final RegExp _stamp = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})T(\d{2})-(\d{2})-(\d{2})(?:-(\d+))?\.db$');

/// يقرأ اسم الملف [fileName] (بدون المجلد) بعد البادئة [namePrefix]
/// (`<db>_backup_`). `null` = ليست نسخةً لهذه القاعدة.
BackupCandidate? parseBackupName(
  String fileName,
  String namePrefix, {
  required String path,
  required DateTime fileModified,
}) {
  if (!fileName.startsWith(namePrefix) || !fileName.endsWith('.db')) return null;
  var rest = fileName.substring(namePrefix.length);
  var kind = BackupKind.regular;
  for (final k in BackupKind.values) {
    if (k.nameTag.isNotEmpty && rest.startsWith(k.nameTag)) {
      kind = k;
      rest = rest.substring(k.nameTag.length);
      break;
    }
  }
  final m = _stamp.firstMatch(rest);
  DateTime stored = fileModified;
  var tie = 0;
  if (m != null) {
    final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    final t = DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
    // DateTime يُطبِّع التواريخ المستحيلة (شهر 13…)؛ نقبل فقط ما بقي كما كُتب.
    if (t.year == v[0] && t.month == v[1] && t.day == v[2]) {
      stored = t;
      tie = int.tryParse(m.group(7) ?? '') ?? 0;
    }
  }
  return BackupCandidate(
    path: path,
    kind: kind,
    storedAt: stored,
    tiebreak: tie,
    fileModified: fileModified,
  );
}

/// الأحدث أولاً: الوقت المخزَّن، ثم لاحقة التصادم، ثم وقت التعديل، ثم المسار (حتمي).
int compareNewestFirst(BackupCandidate a, BackupCandidate b) {
  var c = b.storedAt.compareTo(a.storedAt);
  if (c != 0) return c;
  c = b.tiebreak.compareTo(a.tiebreak);
  if (c != 0) return c;
  c = b.fileModified.compareTo(a.fileModified);
  if (c != 0) return c;
  return b.path.compareTo(a.path);
}

/// المسارات الواجب حذفها وفق السياسة. لا تُرجِع أبداً كل النسخ (نسخةٌ سليمةٌ وحيدةٌ
/// تبقى دائماً) ولا شيئاً من أحدث [minRecent] نسخ عادية.
List<String> selectBackupsToDelete(
  Iterable<BackupCandidate> all, {
  int days = kRetentionDays,
  int minRecent = kRetentionMinRecent,
  int protectedPerKind = kRetentionProtectedPerKind,
}) {
  final sorted = all.toList()..sort(compareNewestFirst);
  if (sorted.length <= 1) return const [];
  final keep = <String>{};

  // الفئة المحمية: أحدث N من كل نوع.
  for (final kind in BackupKind.values.where((k) => k.isProtected)) {
    keep.addAll(sorted
        .where((c) => c.kind == kind)
        .take(protectedPerKind)
        .map((c) => c.path));
  }

  // العادية: أحدث نسخة لكل يوم (آخر [days] أيام فيها نسخ) + أحدث [minRecent].
  final regular = sorted.where((c) => c.kind == BackupKind.regular).toList();
  keep.addAll(regular.take(minRecent).map((c) => c.path));
  final seenDays = <String>[];
  for (final c in regular) {
    if (seenDays.contains(c.dayKey)) continue;
    if (seenDays.length >= days) break;
    seenDays.add(c.dayKey);
    keep.add(c.path);
  }

  // حارس أخير: لا نُفرغ المجلد أبداً (مثلاً لو لا نسخ عادية والمحمية خارج السقف).
  if (keep.isEmpty) keep.add(sorted.first.path);
  return [for (final c in sorted) if (!keep.contains(c.path)) c.path];
}
