// زائفاتٌ لاختبارات ودجت استيراد/تصدير القوالب — بلا قاعدةٍ ولا حوارِ نظام.
//
// المستودعُ الزائفُ يخزّن قوالبَه في ذاكرةٍ ويقلّد عقدَ ما تستعمله الخدمةُ
// (قراءةُ الأسماء · تحديثُ الاسم · تصديرٌ/استيرادٌ JSON · حفظُ التخطيط)، وخدمةُ
// الملفّات الزائفةُ تسجّل ما كُتب وتُسلّم ما يُراد «اختياره».

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_save_result.dart';
import 'package:picpos_erp/domain/repositories/invoice_templates_repository.dart';
import 'package:picpos_erp/services/template_io/template_file_service.dart';

final _t0 = DateTime.utc(2026, 1, 1);

InvoiceTemplate fakeTemplateRow(
  int id,
  String name, {
  String category = 'invoice',
}) => InvoiceTemplate(
  id: id,
  name: name,
  type: 'a4',
  templateCategory: category,
  isDefault: false,
  paperSize: 'A4',
  paperWidth: 210,
  paperHeight: 297,
  margins: '10,10,10,10',
  defaultFont: 'Cairo',
  defaultFontSize: 10,
  isActive: true,
  layoutVersion: 2,
  createdAt: _t0,
  updatedAt: _t0,
);

InvoiceTemplateElement fakeHeaderElement(int templateId) =>
    InvoiceTemplateElement(
      id: templateId,
      templateId: templateId,
      elementType: 'variable',
      content: 'company_name',
      labelAr: 'اسم الشركة',
      rowIndex: 0,
      sortOrder: 0,
      flexWidth: 1,
      xPosition: 0,
      yPosition: 0,
      width: 0,
      height: 0,
      textAlign: 'right',
      fontSize: 10,
      isBold: false,
      isItalic: false,
      fontColor: '#000000',
      borderWidth: 0,
      isVisible: true,
      section: 'header',
      bandId: 'header',
      xMm: 0,
      yMm: 2,
      wMm: 90,
      hMm: 8,
    );

class FakeTemplateRepo implements IInvoiceTemplatesRepository {
  FakeTemplateRepo(List<String> names)
    : rows = [
        for (var i = 0; i < names.length; i++) fakeTemplateRow(i + 1, names[i]),
      ];

  final List<InvoiceTemplate> rows;
  final saves = <({int templateId, TemplateDocument document})>[];
  final categoryOf = <int, String>{};

  int get nextId => rows.isEmpty ? 1 : rows.map((r) => r.id).reduce(_max) + 1;
  static int _max(int a, int b) => a > b ? a : b;

  List<String> get names => [for (final r in rows) r.name];

  @override
  Future<List<InvoiceTemplate>> getAllTemplates() async => List.of(rows);

  @override
  Future<void> updateTemplate(int id, InvoiceTemplatesCompanion c) async {
    final i = rows.indexWhere((r) => r.id == id);
    final Value<String> name = c.name;
    if (i >= 0 && name.present) {
      rows[i] = rows[i].copyWith(name: name.value);
    }
  }

  @override
  Future<String> exportTemplateToJson(int templateId) async {
    final r = rows.firstWhere((r) => r.id == templateId);
    return jsonEncode({
      'schemaVersion': 2,
      'name': r.name,
      'templateCategory': r.templateCategory,
      'paperWidth': r.paperWidth,
      'elements': [
        {'type': 'variable', 'content': 'company_name'},
      ],
      'bindings': <Object>[],
    });
  }

  @override
  Future<int> importTemplateFromJson(String jsonString) async {
    final data = jsonDecode(jsonString) as Map<String, dynamic>;
    final id = nextId;
    rows.add(
      fakeTemplateRow(
        id,
        data['name'] as String,
        category: (data['templateCategory'] as String?) ?? 'invoice',
      ),
    );
    return id;
  }

  @override
  Future<bool> migrateTemplateLayout(int templateId) async => false;

  @override
  Future<InvoiceTemplateWithData?> getTemplateWithData(int id) async {
    final i = rows.indexWhere((r) => r.id == id);
    if (i < 0) return null;
    return InvoiceTemplateWithData(
      template: rows[i],
      elements: [fakeHeaderElement(id)],
      tableSettings: null,
    );
  }

  @override
  Future<TemplateSaveResult> saveTemplateLayout({
    required int templateId,
    required TemplateDocument document,
    String? name,
    String? activateForDocumentType,
    int? activateBranchId,
    String? activateLocale,
  }) async {
    saves.add((templateId: templateId, document: document));
    return TemplateSaveResult(
      elementCount: document.bands.fold<int>(
        0,
        (a, b) => a + b.elements.length,
      ),
      visibleColumnCount: 0,
      activated: false,
    );
  }

  @override
  Future<List<TemplateBinding>> getAllBindings() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTemplateFiles implements TemplateFileService {
  /// ما سيُسلَّم لحوار «اختيار الملفّات». فارغٌ = أُلغي الحوار.
  List<PickedTemplateFile> toPick = const [];
  String? savedBase;
  String? savedJson;
  int saveCalls = 0;
  int pickCalls = 0;

  @override
  Future<bool> saveJson({
    required String dialogTitle,
    required String baseName,
    required String json,
  }) async {
    saveCalls++;
    savedBase = baseName;
    savedJson = json;
    return true;
  }

  @override
  Future<List<PickedTemplateFile>> pickJsonFiles({
    required String dialogTitle,
  }) async {
    pickCalls++;
    return toPick;
  }
}
