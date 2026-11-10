// استيرادُ/تصديرُ/إعادةُ تسمية القوالب — الخدمةُ والفاحصُ.
//
// ما يُقاس: (١) كلُّ رسالةِ رفضٍ تظهر لملفٍّ يستحقّها، (٢) الاستيرادُ لا يستبدل
// ولا يخطف مستنداً، (٣) دورةُ تصديرٍ ⇐ استيرادٍ تُنتج وثيقةً مساويةً — بالثيم
// ونمط الجدول والنصّ الحرّ وملاحظة التذييل ونمط الصندوق وترتيب العناصر.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/invoice_templates_repository_impl.dart';
import 'package:picpos_erp/data/repositories/template_layout_writer.dart';
import 'package:picpos_erp/domain/printing/invoice_footer_setting.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_import_parser.dart';
import 'package:picpos_erp/domain/repositories/invoice_templates_repository.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/template_io/template_file_service.dart';
import 'package:picpos_erp/services/template_io/template_io_service.dart';

const _assets = 'assets/invoice_templates';

PickedTemplateFile _file(String text, [String name = 'f.json']) =>
    PickedTemplateFile(name: name, text: text);

String _minimal({Object? schema = 2, String? name = 'قالب', Object? els}) =>
    jsonEncode({
      'schemaVersion': ?schema,
      'name': ?name,
      'elements': els ?? <Object>[],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('الفاحص — رسائلُ الرفض', () {
    String onlyError(String text) {
      final r = parseTemplateFile(text);
      expect(r.templates, isEmpty, reason: 'قُبل ملفٌ يجب أن يُرفض');
      expect(r.errors, hasLength(1));
      return r.errors.single;
    }

    test('ملفٌّ فارغٌ أو بياضٌ فقط', () {
      expect(onlyError(''), contains('فارغ'));
      expect(onlyError('  \n\t '), contains('فارغ'));
    });

    test('JSON تالف', () {
      expect(onlyError('{"name": '), contains('تالف'));
      expect(onlyError('not json at all'), contains('JSON'));
    });

    test('ليس كائناً ولا قائمة', () {
      expect(onlyError('42'), contains('ليس قالباً'));
      expect(onlyError('"نص"'), contains('ليس قالباً'));
    });

    test('JSON سليمٌ لكنّه ليس قالباً', () {
      expect(
        onlyError('{"hello":"world","items":[1,2]}'),
        contains('ليس ملفَّ قالب'),
      );
    });

    test('نسخةٌ أحدثُ من المدعومة تقول رقمَها', () {
      final msg = onlyError(_minimal(schema: 3));
      expect(msg, contains('أحدث'));
      expect(msg, contains('3'));
    });

    test('نسخةٌ غير صالحة = ملفٌّ تالف', () {
      expect(onlyError(_minimal(schema: 'two')), contains('تالف'));
      expect(onlyError(_minimal(schema: 0)), contains('تالف'));
    });

    test('حقلٌ ناقص: الاسمُ ثم العناصر', () {
      expect(onlyError(_minimal(name: null)), contains('name'));
      expect(onlyError(_minimal(name: '   ')), contains('name'));
      expect(
        onlyError(
          jsonEncode({'schemaVersion': 2, 'name': 'x', 'paperWidth': 80}),
        ),
        contains('elements'),
      );
    });

    test('العناصرُ ليست قائمةَ كائنات', () {
      expect(onlyError(_minimal(els: 'oops')), contains('elements'));
      expect(onlyError(_minimal(els: [1, 2])), contains('تالف'));
    });
  });

  group('الفاحص — ما يُقبل', () {
    test('بلا schemaVersion يُعدّ النسخةَ الأولى ويُقبل', () {
      final r = parseTemplateFile(_minimal(schema: null));
      expect(r.errors, isEmpty);
      expect(r.templates.single.name, 'قالب');
    });

    test('المستورَدُ بلا رابطات وغيرُ افتراضيّ مهما قال الملف', () {
      final text = jsonEncode({
        'schemaVersion': 2,
        'name': 'x',
        'elements': <Object>[],
        'isDefault': true,
        'bindings': [
          {'documentType': 'sales_invoice'},
        ],
      });
      final data = parseTemplateFile(text).templates.single.data;
      expect(data['bindings'], isEmpty);
      expect(data['isDefault'], isFalse);
    });

    test('قائمةُ قوالب: الصالحُ يمرّ والمعطوبُ يُسمّى برقمه', () {
      final text = jsonEncode([
        jsonDecode(_minimal(name: 'أ')),
        {'oops': true},
        jsonDecode(_minimal(name: 'ب')),
      ]);
      final r = parseTemplateFile(text);
      expect(r.templates.map((t) => t.name), ['أ', 'ب']);
      expect(r.errors.single, contains('2'));
    });

    test('قائمةٌ فارغةٌ مرفوضة', () {
      expect(parseTemplateFile('[]').errors.single, contains('لا يحتوي'));
    });

    test('BOM في أوّل الملف لا يكسر القراءة', () {
      expect(parseTemplateFile('\uFEFF${_minimal()}').errors, isEmpty);
    });
  });

  group('تفرُّد الاسم', () {
    test('الحرُّ يبقى كما هو', () {
      expect(uniqueTemplateName('فاتورة', ['أخرى']), 'فاتورة');
    });
    test('المأخوذُ يأخذ (2) ثم (3) — بلا حساسيّةٍ للحالة', () {
      expect(uniqueTemplateName('Inv', ['inv']), 'Inv (2)');
      expect(uniqueTemplateName('Inv', ['Inv', 'Inv (2)']), 'Inv (3)');
      expect(uniqueTemplateName('Inv (2)', ['Inv', 'Inv (2)']), 'Inv (3)');
    });
  });

  group('الخدمة على قاعدةٍ حقيقيّة', () {
    late AppDatabase db;
    late IInvoiceTemplatesRepository repo;
    late TemplateIoService io;

    setUp(() {
      db = AppDatabase.forTesting();
      repo = InvoiceTemplatesRepositoryImpl(db);
      io = TemplateIoService(repo);
    });
    tearDown(() => db.close());

    Future<int> importAsset(String path) async => repo.importTemplateFromJson(
      await File('$_assets/$path').readAsString(),
    );

    Future<InvoiceTemplate> row(int id) async =>
        (await repo.getAllTemplates()).firstWhere((t) => t.id == id);

    group('إعادة التسمية', () {
      test('تُحفظ في القاعدة وتُشذَّب ولا تمسّ غير الاسم', () async {
        final id = await importAsset('a4_sales_tax_invoice.json');
        final before =
            jsonDecode(await repo.exportTemplateToJson(id))
                as Map<String, dynamic>;

        final saved = await io.rename(id, '   اسم جديد  ');

        expect(saved, 'اسم جديد');
        expect((await row(id)).name, 'اسم جديد');
        final after =
            jsonDecode(await repo.exportTemplateToJson(id))
                as Map<String, dynamic>;
        expect(
          after..remove('name'),
          equals(before..remove('name')),
          reason: 'إعادةُ التسمية غيّرت شيئاً غير الاسم',
        );
      });

      test('الفارغُ وبياضٌ فقط يُرفضان والاسمُ لا يتغيّر', () async {
        final id = await importAsset('a4_sales_tax_invoice.json');
        final original = (await row(id)).name;
        for (final bad in ['', '   ']) {
          await expectLater(
            io.rename(id, bad),
            throwsA(isA<TemplateNameException>()),
          );
        }
        expect((await row(id)).name, original);
      });

      test('اسمُ قالبٍ آخر يُرفض، وتغييرُ حالةِ حروف اسمِه هو مسموح', () async {
        final a = await importAsset('a4_sales_tax_invoice.json');
        final b = await importAsset('a4_commercial.json');
        final nameA = (await row(a)).name;

        await expectLater(
          io.rename(b, nameA.toUpperCase()),
          throwsA(isA<TemplateNameException>()),
        );
        expect(await io.rename(a, '${nameA}x'), '${nameA}x');
        expect(await io.rename(a, '${nameA}X'), '${nameA}X');
      });
    });

    group('التصدير', () {
      test(
        'الملفُّ يحمل schemaVersion والوثيقةَ كاملةً وينفذ إلى الاستيراد',
        () async {
          final id = await importAsset('a4_sales_tax_invoice.json');
          final text = await io.exportJson(id);
          final data = jsonDecode(text) as Map<String, dynamic>;

          expect(data['schemaVersion'], 2);
          expect(data['elements'], isA<List>());
          expect((data['elements'] as List), isNotEmpty);
          expect(data['tableSettings'], isNotNull);
          expect(
            parseTemplateFile(text).errors,
            isEmpty,
            reason: 'التصديرُ ينتج ملفّاً يرفضه فاحصُ الاستيراد',
          );
        },
      );

      test(
        'exportToFile يمرّر اسمَ القالب والمحتوى إلى خدمة الملفّات',
        () async {
          final id = await importAsset('a4_sales_tax_invoice.json');
          final fake = _RecordingFiles();
          final ok = await io.exportToFile(
            fake,
            id: id,
            name: 'فاتورتي',
            dialogTitle: 't',
          );
          expect(ok, isTrue);
          expect(fake.savedBase, 'فاتورتي');
          expect((jsonDecode(fake.savedJson!) as Map)['schemaVersion'], 2);
        },
      );

      test('اسمُ الملفّ الافتراضيُّ يُنظَّف ويحفظ العربيّة', () {
        expect(
          templateExportFileName('فاتورة: A4/80 مم'),
          'فاتورة_A4_80_مم.json',
        );
        expect(templateExportFileName('  ***  '), 'template.json');
      });
    });

    group('الاستيراد', () {
      test('قالبٌ جديدٌ دائماً — لا يستبدل، والمكرَّرُ يأخذ (2)', () async {
        final id = await importAsset('a4_sales_tax_invoice.json');
        final name = (await row(id)).name;
        final text = await io.exportJson(id);
        final before = (await repo.getAllTemplates()).length;

        final r1 = await io.importFiles([_file(text)]);
        final r2 = await io.importFiles([_file(text)]);

        expect(r1.errors, isEmpty);
        expect(r1.imported.single.name, '$name (2)');
        expect(r2.imported.single.name, '$name (3)');
        final all = await repo.getAllTemplates();
        expect(all.map((t) => t.id).toSet(), hasLength(before + 2));
        expect((await row(id)).name, name, reason: 'الأصلُ تغيّر');
      });

      test('ملفّان في دفعةٍ بالاسم نفسِه لا يتصادمان', () async {
        final text = _minimal(name: 'مكرر');
        final r = await io.importFiles([_file(text), _file(text)]);
        expect(r.imported.map((t) => t.name), ['مكرر', 'مكرر (2)']);
      });

      test(
        'دفعةٌ مختلطة: الصالحُ يُستورد والمعطوبُ يُبلَّغ باسم ملفّه',
        () async {
          final before = (await repo.getAllTemplates()).length;
          final r = await io.importFiles([
            _file(_minimal(name: 'جيد'), 'good.json'),
            _file('{', 'bad.json'),
            _file(_minimal(schema: 9), 'new.json'),
          ]);
          expect(r.imported.single.name, 'جيد');
          expect(r.errors, hasLength(2));
          expect(r.errors[0], startsWith('bad.json'));
          expect(r.errors[1], startsWith('new.json'));
          expect(await repo.getAllTemplates(), hasLength(before + 1));
        },
      );

      test('الرابطات والافتراضيّ لا تنتقل — لا خطفَ مستند', () async {
        final id = await importAsset('a4_sales_tax_invoice.json');
        await repo.activateBinding(
          templateId: id,
          documentType: 'sales_invoice',
        );
        await repo.setDefaultTemplate(id);
        final text = await io.exportJson(id);
        expect(
          (jsonDecode(text) as Map)['bindings'],
          isNotEmpty,
          reason: 'مقدّمةُ الاختبار',
        );

        final r = await io.importFiles([_file(text)]);

        expect(
          await repo.getBindingsForTemplate(r.imported.single.id),
          isEmpty,
        );
        expect((await row(r.imported.single.id)).isDefault, isFalse);
        expect(await repo.getBindingsForTemplate(id), hasLength(1));
      });

      test('قائمةُ قوالب في ملفٍّ واحد تُستورد كلُّها', () async {
        final text = jsonEncode([
          jsonDecode(_minimal(name: 'ا')),
          jsonDecode(_minimal(name: 'ب')),
        ]);
        final r = await io.importFiles([_file(text)]);
        expect(r.imported, hasLength(2));
      });
    });

    group('حفظ باسم', () {
      test(
        'ينشئ قالباً جديداً بمستند المحرّر ويترك الأصلَ، بلا رابطات',
        () async {
          final id = await importAsset('a4_sales_tax_invoice.json');
          await repo.activateBinding(
            templateId: id,
            documentType: 'sales_invoice',
          );
          final doc = await _read(repo, id);
          final edited = doc.copyWith(
            theme: TemplateTheme.fromAccent('#B91C1C'),
          );

          final newId = await io.saveAs(
            sourceId: id,
            document: edited,
            newName: ' نسختي ',
          );

          expect(newId, isNot(id));
          expect((await row(newId)).name, 'نسختي');
          expect((await _read(repo, newId)).theme?.accent, '#B91C1C');
          expect(
            (await _read(repo, id)).theme?.accent,
            isNot('#B91C1C'),
            reason: 'الأصلُ تلوّث بتعديل «حفظ باسم»',
          );
          expect(await repo.getBindingsForTemplate(newId), isEmpty);
          await expectLater(
            io.saveAs(sourceId: id, document: doc, newName: 'نسختي'),
            throwsA(isA<TemplateNameException>()),
          );
        },
      );
    });

    group('دورة تصدير ⇐ استيراد', () {
      Future<void> expectRoundTrip(int id) async {
        final a = jsonDecode(await io.exportJson(id)) as Map<String, dynamic>;
        final r = await io.importFiles([_file(jsonEncode(a))]);
        final b =
            jsonDecode(await io.exportJson(r.imported.single.id))
                as Map<String, dynamic>;
        for (final m in [a, b]) {
          m
            ..remove('name')
            ..remove('bindings');
        }
        expect(b, equals(a));
      }

      test('كلُّ ملفّات الأصول — جاهزةُ المعرض والأساسيّة', () async {
        final files = Directory(_assets)
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) => f.path.endsWith('.json') && !f.path.endsWith('index.json'),
            )
            .toList();
        expect(files.length, greaterThan(40));
        for (final f in files) {
          final id = await repo.importTemplateFromJson(await f.readAsString());
          await expectRoundTrip(id);
        }
      });

      test(
        'وثيقةٌ بثيمٍ ونصٍّ حرٍّ وملاحظةِ تذييلٍ ونمطِ صندوقٍ وترتيبٍ مخصّص',
        () async {
          final id = await importAsset('ready/a4/ready_a4_sales_modern.json');
          final base = await _read(repo, id);
          final header = base.bands.firstWhere((b) => b.id == BandId.header);
          const free = TemplateElement(
            id: 'free1',
            contentKey: '',
            xMm: 1,
            yMm: 2,
            wMm: 50,
            hMm: 6,
            labelAr: 'نصٌّ حرٌّ — شكراً لزيارتكم',
          );
          const note = TemplateElement(
            id: 'note1',
            contentKey: kSalesInvoiceFooterNoteToken,
            xMm: 0,
            yMm: 1,
            wMm: 150,
            hMm: 8,
            labelAr: 'ملاحظة التذييل',
          );
          final boxed = header.elements.first.copyWith(
            boxStyle: const ElementBoxStyle(
              fillHex: '#FEE2E2',
              borderHex: '#B91C1C',
              borderWidth: 0.6,
              radiusMm: 2,
            ),
          );
          final doc = TemplateDocument(
            paper: base.paper,
            theme: TemplateTheme.fromAccent('#7C3AED'),
            bands: [
              for (final b in base.bands)
                if (b.id == BandId.header)
                  b.copyWith(
                    elements: [
                      free,
                      boxed,
                      ...b.elements.skip(1).toList().reversed,
                    ],
                  )
                else if (b.id == BandId.footer)
                  b.copyWith(elements: [note, ...b.elements])
                else
                  b,
            ],
            table: base.table!.copyWith(
              outerBorder: !base.table!.outerBorder,
              lineColorHex: '#334155',
              headerBackgroundHex: '#EDE9FE',
            ),
          );
          await saveTemplateLayout(db, templateId: id, document: doc);

          await expectRoundTrip(id);

          final copy = await io.importFiles([_file(await io.exportJson(id))]);
          final src = await _read(repo, id);
          final back = await _read(repo, copy.imported.single.id);
          expect(back.theme?.toJson(), src.theme?.toJson());
          expect(back.theme?.accent, '#7C3AED');
          expect(
            _signature(back),
            _signature(src),
            reason: 'الوثيقةُ المستورَدةُ لا تساوي المصدَّرة',
          );
          final keys = _signature(back);
          expect(keys, contains('نصٌّ حرٌّ — شكراً لزيارتكم'));
          expect(keys, contains(kSalesInvoiceFooterNoteToken));
          expect(keys, contains('#FEE2E2'));
          expect(back.table!.lineColorHex, '#334155');
          expect(back.table!.headerBackgroundHex, '#EDE9FE');
          expect(back.table!.outerBorder, src.table!.outerBorder);
        },
      );
    });
  });
}

Future<TemplateDocument> _read(IInvoiceTemplatesRepository repo, int id) async {
  final data = (await repo.getTemplateWithData(id))!;
  return TemplateRenderPipeline.buildDocument(
    template: data.template,
    orderedElements: data.elements,
    tableSettings: data.tableSettings,
  );
}

/// بصمةٌ مرتَّبة لكلِّ ما يُرى: النطاقات فالعناصر بترتيبها (بلا معرّفات الصفوف).
String _signature(TemplateDocument d) {
  final b = StringBuffer('${d.paper.widthMm}x${d.paper.heightMm}|');
  for (final band in d.bands) {
    b.write('[${band.id.name}:${band.heightMm}]');
    for (final e in band.elements) {
      b.write(
        '${e.contentKey}~${e.labelAr}~${e.xMm},${e.yMm},${e.wMm},${e.hMm}'
        '~${e.fontSize}~${e.bold}~${e.visible}~${e.align}~${e.colorHex}'
        '~${e.condition}~${jsonEncode(e.boxStyle.toJson())};',
      );
    }
  }
  final t = d.table;
  if (t != null) {
    b.write(
      'T:${t.outerBorder},${t.horizontalLines},${t.verticalLines},'
      '${t.lineColorHex},${t.headerBackgroundHex},${t.fontSize},'
      '${t.rowHeightMm},${t.autoRowHeight},${t.itemLayout}|',
    );
    for (final c in t.columns) {
      b.write('${c.key}:${c.labelAr}:${c.flex}:${c.visible}:${c.align};');
    }
  }
  b.write('theme:${jsonEncode(d.theme?.toJson())}');
  return b.toString();
}

class _RecordingFiles implements TemplateFileService {
  String? savedBase;
  String? savedJson;

  @override
  Future<bool> saveJson({
    required String dialogTitle,
    required String baseName,
    required String json,
  }) async {
    savedBase = baseName;
    savedJson = json;
    return true;
  }

  @override
  Future<List<PickedTemplateFile>> pickJsonFiles({
    required String dialogTitle,
  }) async => const [];
}
