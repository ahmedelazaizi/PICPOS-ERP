// قراءة إعداد «عكس الملصق أفقياً» من جدول الإعدادات (انظر `label_mirror.dart`).
import '../../data/database/database.dart';
import 'label_mirror.dart';

abstract final class LabelMirrorSetting {
  /// معطّل افتراضياً؛ أي خطأ قراءة ⇒ معطّل (لا يمنع الطباعة).
  /// بلا [db] يُستعمل `AppDatabase()` (نسخة واحدة للتطبيق).
  static Future<bool> isEnabled([AppDatabase? db]) async {
    try {
      return LabelMirror.parse(
        await (db ?? AppDatabase()).getSettingValue(kLabelMirrorSettingKey),
      );
    } catch (_) {
      return false;
    }
  }
}
