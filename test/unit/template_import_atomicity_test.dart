// ذرّيّةُ استيراد القالب: كلُّ ملفٍّ معاملةٌ واحدة.
//
// الفشلُ يُحقَن في **منتصف** الكتابة (بعد أن كُتب صفُّ القالب وعنصرٌ سليمٌ
// وإعداداتُ الجدول): عنصرٌ بحقلٍ من نوعٍ خاطئ، أو رابطٌ معطوب. والمقياسُ في
// القاعدة نفسِها: لا صفَّ يتيماً في أيٍّ من الجداول الأربعة وعددُ القوالب كما كان.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/invoice_templates_repository_impl.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_save_result.dart';
import 'package:picpos_erp/services/template_io/template_file_service.dart';
import 'package:picpos_erp/services/template_io/template_io_service.dart';

const _asset = 'assets/invoice_templates/a4_sales_tax_invoice.json';

/// مستودعٌ حقيقيٌّ تفشل فيه كتابةُ المستند — لمسار «حفظ باسم».
class _FailingLayoutRepo extends InvoiceTemplatesRepositoryImpl {
  _FailingLayoutRepo(super.db);

  @override
  Future<TemplateSaveResult> saveTemplateLayout({
    required int templateId,
    required TemplateDocument document,
    String? name,
    String? activateForDocumentType,
    int? activateBranchId,
    String? activateLocale,
  }) => throw StateError('boom');
}

Map<String, dynamic> _good(String name) => {
  'schemaVersion': 2,
  'name': name,
  'elements': [
    {'type': 'text', 'content': 'أ', 'extraStyles': '{}', 'isBold': true},
    {'type': 'text', 'content': 'ب', 'fontFamily': 'Cairo'},
  ],
  'tableSettings': {'x': 1, 'columnWidths': '[1]'},
};

/// يفشل في منتصف الكتابة: العنصرُ الثاني `fontSize` نصّيّ ⇒ `TypeError`
/// بعد أن كُتب القالبُ والعنصرُ الأوّل.
Map<String, dynamic> _badElement(String name) => {
  ..._good(name),
  'elements': [
    {'type': 'text', 'content': 'سليم'},
    {'type': 'text', 'fontSize': 'ضخم'},
  ],
};

PickedTemplateFile _file(Map<String, dynamic> m, String n) =>
    PickedTemplateFile(name: n, text: jsonEncode(m));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late InvoiceTemplatesRepositoryImpl repo;
  late TemplateIoService io;

  setUp(() {
    db = AppDatabase.forTesting();
    repo = InvoiceTemplatesRepositoryImpl(db);
    io = TemplateIoService(repo);
  });
  tearDown(() => db.close());

  Future<List<int>> counts() async => [
    (await db.select(db.invoiceTemplates).get()).length,
    (await db.select(db.invoiceTemplateElements).get()).length,
    (await db.select(db.invoiceTableSettings).get()).length,
    (await db.select(db.templateBindings).get()).length,
  ];

  group('DAO: importTemplateFromJson', () {
    test('عنصرٌ معطوبٌ في المنتصف ⇒ تراجعٌ كاملٌ ولا قالبَ ناقص', () async {
      final before = await counts();

      await expectLater(
        db.importTemplateFromJson(jsonEncode(_badElement('معطوب'))),
        throwsA(isA<TypeError>()),
      );

      expect(await counts(), before);
      expect(
        (await db.getAllTemplates()).where((t) => t.name == 'معطوب'),
        isEmpty,
      );
    });

    test('رابطٌ معطوبٌ بعد كتابة العناصر والجدول ⇒ تراجعٌ كامل', () async {
      final before = await counts();
      final data = {
        ..._good('رابط معطوب'),
        'bindings': [
          {'documentType': 'sales_invoice'},
          {'copies': 2}, // بلا documentType
        ],
      };

      await expectLater(
        db.importTemplateFromJson(jsonEncode(data)),
        throwsA(isA<FormatException>()),
      );

      expect(await counts(), before);
    });

    test('نجاحٌ كاملٌ: القالبُ وعناصرُه وجدولُه ورابطُه', () async {
      final before = await counts();
      final data = {
        ..._good('سليم'),
        'bindings': [
          {'documentType': 'sales_invoice', 'copies': 3},
        ],
      };

      final id = await db.importTemplateFromJson(jsonEncode(data));

      final d = (await db.getTemplateWithData(id))!;
      expect(d.template.name, 'سليم');
      expect(d.elements.map((e) => e.content), ['أ', 'ب']);
      expect(d.elements.first.isBold, isTrue);
      expect(d.elements.last.fontFamily, 'Cairo');
      expect(d.tableSettings, isNotNull);
      final bindings = await db.getBindingsForTemplate(id);
      expect(bindings.single.copies, 3);
      expect(await counts(), [
        before[0] + 1,
        before[1] + 2,
        before[2] + 1,
        before[3] + 1,
      ]);
    });

    test('فشلٌ بعد نجاحٍ سابقٍ لا يمسّ القالبَ الناجح', () async {
      final okId = await db.importTemplateFromJson(jsonEncode(_good('ناجح')));
      final afterOk = await counts();

      await expectLater(
        db.importTemplateFromJson(jsonEncode(_badElement('فاشل'))),
        throwsA(isA<TypeError>()),
      );

      expect(await counts(), afterOk);
      expect((await db.getTemplateWithData(okId))!.elements, hasLength(2));
    });

    test('تصديرٌ ثم استيرادٌ: الوثيقةُ مساويةٌ (عدا الاسم)', () async {
      final id = await db.importTemplateFromJson(
        await File(_asset).readAsString(),
      );
      final first =
          jsonDecode(await db.exportTemplateToJson(id)) as Map<String, dynamic>;

      final copy = await db.importTemplateFromJson(jsonEncode(first));
      final second =
          jsonDecode(await db.exportTemplateToJson(copy))
              as Map<String, dynamic>;

      expect(second..remove('name'), equals(first..remove('name')));
      expect(
        (first['elements'] as List),
        isNotEmpty,
        reason: 'الأصلُ فارغٌ فالمقارنةُ بلا معنى',
      );
    });
  });

  group('الخدمة: دفعةُ ملفّات', () {
    test('[سليم، معطوب، سليم] ⇒ ٢ مستوردان وفشلٌ واحدٌ باسم الملف', () async {
      final before = await counts();

      final report = await io.importFiles([
        _file(_good('أول'), 'one.json'),
        _file(_badElement('وسط'), 'bad.json'),
        _file(_good('ثالث'), 'three.json'),
      ]);

      expect(report.imported.map((t) => t.name), ['أول', 'ثالث']);
      expect(report.errors, hasLength(1));
      expect(report.errors.single, startsWith('bad.json'));
      // سليمان: ٢ قالب + ٤ عناصر + ٢ جدول؛ والمعطوبُ لم يترك شيئاً.
      expect(await counts(), [
        before[0] + 2,
        before[1] + 4,
        before[2] + 2,
        before[3],
      ]);
      final names = (await db.getAllTemplates()).map((t) => t.name);
      expect(names, isNot(contains('وسط')));
    });

    test('تصادمُ الأسماء يُعاد تسميتُه داخل المعاملة نفسِها', () async {
      final before = await counts();
      final report = await io.importFiles([
        _file(_good('مكرر'), 'a.json'),
        _file(_good('مكرر'), 'b.json'),
      ]);

      expect(report.errors, isEmpty);
      expect(report.imported.map((t) => t.name), ['مكرر', 'مكرر (2)']);
      expect(await counts(), [
        before[0] + 2,
        before[1] + 4,
        before[2] + 2,
        before[3],
      ]);
    });

    test('«حفظ باسم»: فشلُ كتابة المستند لا يُبقي نسخةً يتيمة', () async {
      final id = await db.importTemplateFromJson(
        await File(_asset).readAsString(),
      );
      final before = await counts();
      final failing = TemplateIoService(_FailingLayoutRepo(db));

      await expectLater(
        failing.saveAs(
          sourceId: id,
          document: const TemplateDocument(
            paper: PaperSpec.continuous(widthMm: 80, margins: MarginsMm.all(5)),
            bands: [],
          ),
          newName: 'نسخة جديدة',
        ),
        throwsA(isA<StateError>()),
      );

      expect(await counts(), before);
    });
  });
}
