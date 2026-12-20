// DEFECT-344: إعدادات نسخة سابقة تدلّ على PostgreSQL لا تُتَّبع بصمت.
//
// نسخة جديدة على جهاز سبق أن ثُبّت عليه PicPos ترث `shared_preferences.json`
// من `%APPDATA%` (db_mode=postgres / network_mode=server) فتتخطى المعالج
// الأول وتتصل بقاعدة PostgreSQL المحلية دون علم المستخدم. هذا الحارس يُستدعى
// من `main()` **قبل أي اتصال بقاعدة بيانات**، ويطلب قرار المستخدم.
//
// الشرط (الأضيق الآمن) — كلها معاً:
//  1) الإعدادات القديمة تدلّ على PostgreSQL (`db_mode=postgres` أو
//     `network_mode=server`)؛
//  2) لا علامة إقرار لهذه النسخة (`startup_guard_ack_v1`) — تُكتب حين
//     يختار المستخدم «المتابعة»، فلا يُسأل مرة ثانية؛
//  3) لا ملف قاعدة SQLite محلي — من شغّل هذه النسخة محلياً (المعالج الأول
//     أو الاستخدام العادي) له ملف قاعدة، فالإعدادات من صنعه لا موروثة.
//
// ممنوع هنا حذف أي قاعدة أو ملف بيانات. «البدء من جديد» ينقل ملف الإعدادات
// القديم فقط إلى `shared_preferences.json.bak-<التاريخ>`.
import 'dart:convert';
import 'dart:io';

/// علامة الإقرار (تُكتب عبر SharedPreferences فتظهر في الملف بالبادئة
/// `flutter.`).
const String kStartupGuardAckKey = 'startup_guard_ack_v1';

enum StaleSettingsDecision { continueWithOld, startFresh, cancel }

enum StartupGuardResult {
  /// لا حاجة للحارس: يُكمل الإقلاع كالمعتاد.
  notNeeded,

  /// اختار المستخدم المتابعة بالإعدادات القديمة (كُتبت علامة الإقرار).
  continuedWithOld,

  /// نُقل ملف الإعدادات القديم إلى نسخة احتياطية وأُعيد تحميل الإعدادات.
  startedFresh,

  /// ألغى المستخدم: يجب إنهاء العملية دون أي اتصال.
  cancelled,

  /// تعذّر نقل الملف القديم: لا يُكمل الإقلاع (لا اتصال صامت).
  failed,
}

extension StartupGuardResultX on StartupGuardResult {
  /// هل يجوز لـ `main()` متابعة الإقلاع (فتح القواعد) بعد الحارس؟
  bool get allowsBoot =>
      this == StartupGuardResult.notNeeded ||
      this == StartupGuardResult.continuedWithOld ||
      this == StartupGuardResult.startedFresh;
}

Object? _pref(Map<String, Object?> prefs, String key) =>
    prefs['flutter.$key'] ?? prefs[key];

/// هل الإعدادات تدلّ على PostgreSQL/وضع خادم؟ (قراءة خالصة)
bool prefsIndicatePostgres(Map<String, Object?> prefs) {
  final mode = _pref(prefs, 'db_mode');
  final net = _pref(prefs, 'network_mode');
  return mode == 'postgres' || net == 'server';
}

bool prefsHaveStartupAck(Map<String, Object?> prefs) =>
    _pref(prefs, kStartupGuardAckKey) == true;

Map<String, Object?> readPrefsFile(File file) {
  try {
    if (!file.existsSync()) return {};
    final d = jsonDecode(file.readAsStringSync());
    return d is Map ? Map<String, Object?>.from(d) : {};
  } catch (_) {
    return {};
  }
}

/// ينقل [file] إلى `<name>.bak-<yyyyMMdd-HHmmss>` (ويضيف `-n` عند التعارض)
/// دون أن يستبدل نسخة سابقة. لا يحذف شيئاً.
File moveToBackupName(File file, DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp = '${now.year.toString().padLeft(4, '0')}${two(now.month)}'
      '${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
  var target = '${file.path}.bak-$stamp';
  var n = 1;
  while (File(target).existsSync()) {
    target = '${file.path}.bak-$stamp-$n';
    n++;
  }
  return file.renameSync(target);
}

/// يُشغَّل قبل أي اتصال بقاعدة بيانات. لا يستقبل أي اتصال أصلاً.
///
/// [askUser] يعرض الشاشة ويعيد القرار؛ [acknowledge] يكتب علامة الإقرار؛
/// [reloadPrefs] يُعيد تحميل SharedPreferences بعد نقل الملف.
Future<StartupGuardResult> runStartupGuard({
  required File prefsFile,
  required Future<bool> Function() localSqliteExists,
  required Future<StaleSettingsDecision> Function() askUser,
  required Future<void> Function() acknowledge,
  required Future<void> Function() reloadPrefs,
  DateTime Function()? now,
}) async {
  final prefs = readPrefsFile(prefsFile);
  // قراءة رخيصة أولاً: لا نفحص القرص إن لم تكن الإعدادات PostgreSQL أصلاً.
  if (!prefsIndicatePostgres(prefs) || prefsHaveStartupAck(prefs)) {
    return StartupGuardResult.notNeeded;
  }
  if (await localSqliteExists()) return StartupGuardResult.notNeeded;

  final decision = await askUser();
  switch (decision) {
    case StaleSettingsDecision.cancel:
      return StartupGuardResult.cancelled;
    case StaleSettingsDecision.continueWithOld:
      await acknowledge();
      return StartupGuardResult.continuedWithOld;
    case StaleSettingsDecision.startFresh:
      try {
        moveToBackupName(prefsFile, (now ?? DateTime.now)());
        await reloadPrefs();
      } catch (_) {
        return StartupGuardResult.failed;
      }
      return StartupGuardResult.startedFresh;
  }
}
