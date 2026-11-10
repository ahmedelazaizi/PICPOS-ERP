// ملفّاتُ القوالب على القرص — واجهةٌ قابلةٌ للاستبدال في الاختبارات.
//
// الحزمةُ المعتمدةُ في المشروع هي `file_picker` (‏`FilePicker.saveFile` و
// `FilePicker.pickFiles`) وهي ما يستعمله المصمّمُ القديمُ وقماشُ الملصق
// (‏`template_json_file.dart`). فهذه الواجهةُ تُعيد استعمالَها ولا تضيف تبعيّة،
// وتُخفيها خلف عقدٍ صغيرٍ كي لا يحتاج اختبارُ الودجت حوارَ نظامٍ حقيقيّاً.

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

/// ملفٌّ اختاره المستخدمُ: اسمُه ونصُّه.
class PickedTemplateFile {
  const PickedTemplateFile({required this.name, required this.text});

  final String name;
  final String text;
}

abstract class TemplateFileService {
  /// يحفظ [json] في ملفٍّ يختاره المستخدم. `false` حين يُلغي الحوار.
  Future<bool> saveJson({
    required String dialogTitle,
    required String baseName,
    required String json,
  });

  /// يختار ملفّاتِ `.json` (واحداً أو أكثر). قائمةٌ فارغةٌ حين يُلغي الحوار.
  Future<List<PickedTemplateFile>> pickJsonFiles({required String dialogTitle});
}

/// اسمُ ملفّ التصدير من اسم القالب — الحروفُ العربيّةُ والرقميّةُ تبقى،
/// وما عداها `_`.
String templateExportFileName(String templateName) {
  final cleaned = templateName
      .trim()
      .replaceAll(RegExp(r'[^\w\u0600-\u06FF]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return '${cleaned.isEmpty ? 'template' : cleaned}.json';
}

class FilePickerTemplateFileService implements TemplateFileService {
  const FilePickerTemplateFileService();

  @override
  Future<bool> saveJson({
    required String dialogTitle,
    required String baseName,
    required String json,
  }) async {
    final pretty = const JsonEncoder.withIndent('  ').convert(jsonDecode(json));
    final path = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: templateExportFileName(baseName),
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (path == null) return false;
    await File(path).writeAsString(pretty, flush: true);
    return true;
  }

  @override
  Future<List<PickedTemplateFile>> pickJsonFiles({
    required String dialogTitle,
  }) async {
    final result = await FilePicker.pickFiles(
      dialogTitle: dialogTitle,
      type: FileType.custom,
      allowedExtensions: ['json'],
      allowMultiple: true,
      withData: true,
    );
    if (result == null) return const [];
    final files = <PickedTemplateFile>[];
    for (final f in result.files) {
      final bytes = f.bytes;
      final path = f.path;
      final text = bytes != null
          ? utf8.decode(bytes, allowMalformed: true)
          : path != null
          ? utf8.decode(await File(path).readAsBytes(), allowMalformed: true)
          : '';
      files.add(PickedTemplateFile(name: f.name, text: text));
    }
    return files;
  }
}
