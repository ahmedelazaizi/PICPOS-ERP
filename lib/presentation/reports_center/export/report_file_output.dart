import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../../services/printing/pdf_compute_helper.dart';

/// أين يذهب الملف بعد إنشائه: قرص هذا الجهاز أو طابعته.
abstract interface class ReportFileOutput {
  /// `null` = أغلق المستخدم نافذة الحفظ، وهذا ليس خطأ.
  Future<String?> choosePath(String suggestedName, ReportFileFormat format);
  Future<String?> chooseFolder();
  Future<void> save(String path, List<int> bytes);

  /// `false` = أغلق المستخدم نافذة الطباعة.
  Future<bool> printPdf(Uint8List bytes, String name, PdfPageFormat page);
  Future<void> reveal(String path);
}

class DesktopReportFileOutput implements ReportFileOutput {
  const DesktopReportFileOutput();

  @override
  Future<String?> choosePath(
    String suggestedName,
    ReportFileFormat format,
  ) async {
    final path = await FilePicker.saveFile(
      dialogTitle: tr('حفظ التقرير'),
      fileName: suggestedName,
      type: FileType.custom,
      allowedExtensions: [format.extension],
    );
    // من يكتب اسماً بلا امتداد يحصل على ملف لا يفتحه ويندوز.
    return path == null ||
            path.toLowerCase().endsWith('.${format.extension}')
        ? path
        : '$path.${format.extension}';
  }

  @override
  Future<String?> chooseFolder() =>
      FilePicker.getDirectoryPath(dialogTitle: tr('مجلد حفظ التقارير'));

  @override
  Future<void> save(String path, List<int> bytes) =>
      File(path).writeAsBytes(bytes, flush: true);

  /// السجل على الرئيسي كتب «تجهيز تقرير للطباعة»، فلا سطر ثانٍ هنا.
  @override
  Future<bool> printPdf(Uint8List bytes, String name, PdfPageFormat page) =>
      PdfComputeHelper.layoutBytes(bytes, name: name, format: page);

  @override
  Future<void> reveal(String path) async {
    await Process.start('explorer.exe', ['/select,', path]);
  }
}
