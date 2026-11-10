// عملياتُ القالب الملفّيّة: إعادةُ تسمية · حفظٌ باسم · تصدير · استيراد.
//
// طبقةٌ رقيقةٌ فوق [IInvoiceTemplatesRepository] — لا SQL هنا. والتصديرُ
// والاستيرادُ يمرّان بـ`exportTemplateToJson`/`importTemplateFromJson` اللذين
// يعرفان كلَّ حقلٍ (الثيمُ في `columnsJson` · نمطُ الصندوق في `extraStyles` ·
// ترتيبُ العناصر)، فلا نسخةَ يدويّةَ تنسى حقلاً جديداً.

import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart' show InvoiceTemplatesCompanion;
import '../../domain/printing/template_document.dart';
import '../../domain/printing/template_import_parser.dart';
import '../../domain/repositories/invoice_templates_repository.dart';
import 'template_file_service.dart';

/// اسمٌ مرفوضٌ (فارغٌ أو مأخوذ) — الرسالةُ عربيّةٌ جاهزةٌ للعرض.
class TemplateNameException implements Exception {
  const TemplateNameException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ImportedTemplate {
  const ImportedTemplate({
    required this.id,
    required this.name,
    required this.category,
  });
  final int id;
  final String name;
  final String category;
}

class TemplateImportReport {
  const TemplateImportReport({
    this.imported = const [],
    this.errors = const [],
  });
  final List<ImportedTemplate> imported;
  final List<String> errors;
}

class TemplateIoService {
  TemplateIoService(this._repo);

  final IInvoiceTemplatesRepository _repo;

  Future<Set<String>> _names({int? exceptId}) async => {
    for (final t in await _repo.getAllTemplates())
      if (t.id != exceptId) t.name,
  };

  /// يتحقّق من اسمٍ جديد ويُرجعه مشذَّباً — أو يرمي [TemplateNameException].
  Future<String> validateName(String raw, {int? exceptId}) async {
    final name = raw.trim();
    if (name.isEmpty) {
      throw TemplateNameException(tr('اسم القالب مطلوب.'));
    }
    final taken = (await _names(
      exceptId: exceptId,
    )).any((n) => n.trim().toLowerCase() == name.toLowerCase());
    if (taken) {
      throw TemplateNameException(
        tr('يوجد قالبٌ آخر بالاسم «{p0}» — اختر اسماً مختلفاً.', {'p0': name}),
      );
    }
    return name;
  }

  /// اقتراحُ اسمٍ حرٍّ قريبٍ من [base].
  Future<String> suggestName(String base) async =>
      uniqueTemplateName(base, await _names());

  /// يعيد تسمية القالب ويحفظ فوراً؛ ولا يلمس شيئاً غير الاسم. يُرجع الاسمَ المشذَّب.
  Future<String> rename(int id, String newName) async {
    final name = await validateName(newName, exceptId: id);
    await _repo.updateTemplate(
      id,
      InvoiceTemplatesCompanion(name: Value(name)),
    );
    return name;
  }

  /// نصُّ ملفِّ التصدير: ‏`schemaVersion` + الوثيقةُ الكاملةُ كما في القاعدة.
  Future<String> exportJson(int id) => _repo.exportTemplateToJson(id);

  /// يكتب القالبَ في ملفٍّ يختاره المستخدم. `false` حين يُلغي الحوار.
  Future<bool> exportToFile(
    TemplateFileService files, {
    required int id,
    required String name,
    required String dialogTitle,
  }) async => files.saveJson(
    dialogTitle: dialogTitle,
    baseName: name,
    json: await exportJson(id),
  );

  /// «حفظ باسم»: قالبٌ **جديدٌ** يحمل خصائصَ [sourceId] ومستندَ [document]
  /// (بما فيه ما لم يُحفظ بعد)، بلا رابطات. الأصلُ لا يُمسّ.
  Future<int> saveAs({
    required int sourceId,
    required TemplateDocument document,
    required String newName,
  }) async {
    final name = await validateName(newName);
    final json =
        jsonDecode(await _repo.exportTemplateToJson(sourceId))
            as Map<String, dynamic>;
    json
      ..['name'] = name
      ..['bindings'] = const <Object>[]
      ..['isDefault'] = false;
    final id = await _repo.importTemplateFromJson(jsonEncode(json));
    try {
      await _repo.saveTemplateLayout(templateId: id, document: document);
    } catch (_) {
      // الاستيرادُ ذرّيّ، لكنّ كتابةَ المستند خطوةٌ ثانية: إن فشلت فلا نُبقي
      // نسخةً بمحتوى الأصل بدل ما طلبه المستخدم.
      await _repo.deleteTemplate(id);
      rethrow;
    }
    return id;
  }

  /// يستورد كلَّ قالبٍ صالحٍ كـ**جديد** (لا يستبدل شيئاً)، والمكرَّرُ اسمُه
  /// يأخذ « (2)». أخطاءُ كلِّ ملفٍّ تُجمع ولا توقف البقيّة.
  Future<TemplateImportReport> importFiles(
    List<PickedTemplateFile> files,
  ) async {
    final taken = await _names();
    final imported = <ImportedTemplate>[];
    final errors = <String>[];

    for (final file in files) {
      final parsed = parseTemplateFile(file.text);
      for (final e in parsed.errors) {
        errors.add('${file.name}: $e');
      }
      for (final t in parsed.templates) {
        final name = uniqueTemplateName(t.name, taken);
        final data = {...t.data, 'name': name};
        try {
          final id = await _repo.importTemplateFromJson(jsonEncode(data));
          taken.add(name);
          imported.add(
            ImportedTemplate(id: id, name: name, category: t.category),
          );
        } catch (e) {
          errors.add('${file.name}: $e');
        }
      }
    }
    return TemplateImportReport(imported: imported, errors: errors);
  }
}
