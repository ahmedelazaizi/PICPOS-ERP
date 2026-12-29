import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../../core/config/data_dir.dart';

/// ملفات التقارير المجدولة على قرص الرئيسي، واسم كل ملف معرّف تشغيله: إعادة
/// المحاولة تكتب فوق ملفها ولا تترك نسخة ثانية.
class ReportFileStore {
  ReportFileStore({Future<Directory> Function()? directory})
      : _directory = directory ?? _default;

  final Future<Directory> Function() _directory;

  static Future<Directory> _default() async =>
      Directory(p.join((await DataDir.support()).path, 'report_files'));

  /// [name] من قاعدة البيانات: اسم وحده، فلا يخرج من المجلد.
  Future<File> _file(String name) async =>
      File(p.join((await _directory()).path, p.basename(name)));

  Future<void> write(String name, Uint8List bytes) async {
    final file = await _file(name);
    await file.parent.create(recursive: true);
    await _replace(file, bytes);
  }

  /// `null` = حُذف، أو أُنشئ على جهاز آخر.
  Future<Uint8List?> read(String name) async {
    final file = await _file(name);
    return await file.exists() ? file.readAsBytes() : null;
  }

  Future<void> delete(String name) async {
    final file = await _file(name);
    if (await file.exists()) await file.delete();
  }

  /// نسخة في مجلد اختاره المستخدم. يرمي [FileSystemException] إن غاب المجلد:
  /// لا يُنشأ، فقد يكون قرصاً شبكياً غير متصل.
  Future<void> copyTo(String folder, String name, Uint8List bytes) async {
    if (!await Directory(folder).exists()) {
      throw FileSystemException('Missing folder', folder);
    }
    await _replace(File(p.join(folder, name)), bytes);
  }

  /// يُكتب باسم مؤقت ثم يُنقل: انقطاع أثناء الكتابة لا يترك ملفاً ناقصاً باسمه.
  static Future<void> _replace(File target, Uint8List bytes) async {
    final partial = File('${target.path}.part');
    await partial.writeAsBytes(bytes, flush: true);
    await partial.rename(target.path);
  }
}
