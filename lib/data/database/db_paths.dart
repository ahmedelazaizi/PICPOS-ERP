import 'package:path/path.dart' as p;
import '../../core/config/app_config.dart';
import '../../core/config/brand.dart';
import '../../core/config/data_dir.dart';

// مسارات ملف القاعدة — منقولة من connection_io.dart كما هي (بلا تغيير سلوك) لتخفيف
// حجم الملف (سقف file_size_ratchet). connection_io يعيد تصديرها فلا يتغيّر أي مستورد.

/// اسم ملف الداتابيز = `<العلامة>_<flavor>.db`.
///
/// بيمنع تصادم البيانات لما يتثبت أكتر من منتج على نفس الجهاز — سواء
/// flavors مختلفة من نفس العلامة، أو علامتين مستقلتين (UralCash / PicPos).
///
/// **حرج:** لـ UralCash لازم الناتج يفضل مطابق حرف بحرف للأسماء القديمة،
/// وإلا كل تركيب قائم هيدوّر على ملف مش موجود ويبدأ بداتابيز فاضية.
/// `Brand.dbPrefix` = `'uralcash'` و `flavor.code` بيدّي نفس اللاحقة
/// القديمة لكل الـ ٧ flavors — مثبَّت في `test/unit/brand_isolation_test.dart`.
String getDatabaseFileName() => databaseFileNameFor(AppConfig.flavor);

/// نسخة قابلة للاختبار من [getDatabaseFileName] — بتاخد الـ flavor كمُعامل
/// بدل ما تقراه من الإعداد العام، عشان الاختبار يغطي الـ ٧ في مرة واحدة.
String databaseFileNameFor(AppFlavor flavor) =>
    '${Brand.dbPrefix}_${flavor.code}.db';

/// Get the current database file path
Future<String> getDatabasePath() async {
  final dbFolder = await DataDir.documents();
  return p.join(dbFolder.path, getDatabaseFileName());
}
