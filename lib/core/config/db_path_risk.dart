// فحص موضع ملف القاعدة (H1: .agents/qa/db_corruption_bulk_invoices.md).
//
// WAL يعتمد على ذاكرة مشتركة `-shm` ولا يعمل بأمان على مسار شبكي (UNC)؛
// ومزامنة OneDrive قد تلتقط `.db` و`-wal` في لحظتين مختلفتين. **تحذير فقط**
// ولا يمنع التشغيل. التحذير يُعرض مرة واحدة لكل جلسة (db_path_warning.dart).
import 'dart:io';

enum DbPathRisk { network, oneDrive }

/// يصنّف [dbPath]؛ `null` = لا خطر ظاهر. [env] للاختبار (الافتراضي بيئة العملية).
DbPathRisk? classifyDbPath(String dbPath, {Map<String, String>? env}) {
  final path = dbPath.replaceAll('/', r'\');
  if (path.startsWith(r'\\')) return DbPathRisk.network; // UNC و\\?\UNC\
  final lower = path.toLowerCase();
  final e = env ?? Platform.environment;
  for (final k in const ['OneDrive', 'OneDriveCommercial', 'OneDriveConsumer']) {
    final root = e[k];
    if (root == null || root.trim().isEmpty) continue;
    var r = root.replaceAll('/', r'\').toLowerCase();
    if (!r.endsWith(r'\')) r = '$r\\';
    if (lower.startsWith(r) || '$lower\\'.startsWith(r)) return DbPathRisk.oneDrive;
  }
  // مجلد باسم OneDrive أو "OneDrive - <org>" في أي مستوى من المسار.
  for (final seg in lower.split(r'\')) {
    if (seg == 'onedrive' || seg.startsWith('onedrive -')) return DbPathRisk.oneDrive;
  }
  return null;
}

/// التحذير المعلّق لهذه الجلسة (يضبطه main عند الإقلاع، وتعرضه الواجهة مرة).
DbPathRisk? pendingDbPathRisk;
