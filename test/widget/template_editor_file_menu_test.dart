// محرّرُ النماذج: حالةُ الحفظ · Ctrl+S · قائمة «ملف» (حفظ باسم · إعادة تسمية ·
// تصدير · استيراد). المستودعُ في الذاكرة والملفّاتُ زائفةٌ — لا حوارَ نظام.
//
// القاعدةُ التي تُقاس: لا يضيع تعديلٌ غيرُ محفوظ بصمت — الاستيرادُ لا يستبدل
// المفتوح، والتصديرُ يسأل عن الحفظ، و«حفظ باسم» لا يلوّث الأصل.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/data/providers/template_io_providers.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/screens/template_editor_picpos_screen.dart';
import 'package:picpos_erp/services/template_io/template_file_service.dart';

import '../helpers/fake_template_io.dart';

const _name = 'قالب المحرر';

String _file(String name) => jsonEncode({
  'schemaVersion': 2,
  'name': name,
  'templateCategory': 'invoice',
  'elements': <Object>[],
});

void main() {
  late FakeTemplateRepo repo;
  late FakeTemplateFiles files;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, {double width = 1920}) async {
    repo = FakeTemplateRepo([_name, 'قالب آخر']);
    files = FakeTemplateFiles();
    tester.view.physicalSize = Size(width, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          invoiceTemplatesRepositoryProvider.overrideWithValue(repo),
          templateFileServiceProvider.overrideWithValue(files),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: TemplateEditorPicposScreen(templateId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  /// تعديلٌ حقيقيٌّ يمسّ المستند: تغييرُ الورق إلى A5.
  Future<void> makeDirty(WidgetTester tester) async {
    await tester.tap(find.text('A5'));
    await tester.pumpAndSettle();
    expect(find.text('● غير محفوظ'), findsOneWidget);
  }

  Future<void> choose(WidgetTester tester, String itemKey) async {
    await tester.tap(find.byKey(const Key('editor-file-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(itemKey)));
    await tester.pumpAndSettle();
  }

  Future<void> typeName(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('template-name-field')), text);
    await tester.tap(find.byKey(const Key('template-name-confirm')));
    await tester.pumpAndSettle();
  }

  group('حالةُ الحفظ و Ctrl+S', () {
    testWidgets('«محفوظ» عند الفتح، «غير محفوظ» بعد تعديل، وزرُّ حفظ يعيدها', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('✓ محفوظ'), findsOneWidget);
      expect(find.text('● غير محفوظ'), findsNothing);

      await makeDirty(tester);
      expect(find.text('✓ محفوظ'), findsNothing);

      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.text('✓ محفوظ'), findsOneWidget);
      expect(repo.saves, hasLength(1));
      expect(repo.saves.single.templateId, 1);
      expect(
        repo.saves.single.document.paper.widthMm,
        148,
        reason: 'التعديلُ لم يصل ما يُحفظ',
      );
      await drain(tester);
    });

    testWidgets('Ctrl+S يحفظ', (tester) async {
      await open(tester);
      await makeDirty(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(repo.saves, hasLength(1));
      expect(find.text('✓ محفوظ'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('حرف S وحده لا يحفظ', (tester) async {
      await open(tester);
      await makeDirty(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pumpAndSettle();
      expect(repo.saves, isEmpty);
      await drain(tester);
    });

    testWidgets('حارسُ المغادرة ما زال يسأل عند وجود تعديلات', (tester) async {
      await open(tester);
      await makeDirty(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.text('هل تريد مغادرة المحرر دون حفظ التغييرات؟'),
        findsOneWidget,
      );
      await tester.tap(find.text('متابعة التحرير'));
      await tester.pumpAndSettle();
      await drain(tester);
    });
  });

  group('قائمة «ملف»', () {
    for (final w in [1024.0, 1920.0]) {
      testWidgets('عند ${w.toInt()}px: ظاهرةٌ بعناصرها الأربعة بلا فيض', (
        tester,
      ) async {
        await open(tester, width: w);
        expect(find.text('ملف'), findsOneWidget);
        await tester.tap(find.byKey(const Key('editor-file-menu')));
        await tester.pumpAndSettle();
        for (final k in [
          'editor-file-save-as',
          'editor-file-rename',
          'editor-file-export',
          'editor-file-import',
        ]) {
          expect(find.byKey(Key(k)), findsOneWidget, reason: k);
        }
        expect(find.text('حفظ باسم…'), findsOneWidget);
        expect(find.text('إعادة تسمية…'), findsOneWidget);
        expect(find.text('تصدير…'), findsOneWidget);
        expect(find.text('استيراد…'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('editor-file-rename')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('template-name-cancel')));
        await tester.pumpAndSettle();
        await drain(tester);
      });
    }
  });

  group('حفظ باسم', () {
    testWidgets('قالبٌ جديد بمستند المحرّر غير المحفوظ، يُفتح، والأصلُ يبقى', (
      tester,
    ) async {
      await open(tester);
      await makeDirty(tester);

      await choose(tester, 'editor-file-save-as');
      final field = tester.widget<TextField>(
        find.byKey(const Key('template-name-field')),
      );
      expect(field.controller!.text, '$_name (2)');

      await typeName(tester, ' نسخة جديدة ');

      expect(repo.names, [_name, 'قالب آخر', 'نسخة جديدة']);
      expect(repo.saves, hasLength(1));
      expect(repo.saves.single.templateId, 3);
      expect(
        repo.saves.single.document.paper.widthMm,
        148,
        reason: 'القالبُ الجديدُ لم يأخذ تعديلاتِ المحرّر',
      );
      expect(
        find.text('نسخة جديدة'),
        findsOneWidget,
        reason: 'العنوانُ لم ينتقل للجديد',
      );
      expect(find.text('✓ محفوظ'), findsOneWidget);
      expect(repo.rows.first.name, _name);
      await drain(tester);
    });

    testWidgets('اسمٌ موجودٌ أو فارغٌ يُرفض والحوارُ يبقى ولا يُنشأ شيء', (
      tester,
    ) async {
      await open(tester);
      await choose(tester, 'editor-file-save-as');

      await typeName(tester, 'قالب آخر');
      expect(find.textContaining('يوجد قالبٌ آخر'), findsOneWidget);
      await typeName(tester, '  ');
      expect(find.text('اسم القالب مطلوب.'), findsOneWidget);

      expect(repo.rows, hasLength(2));
      expect(repo.saves, isEmpty);
      await tester.tap(find.byKey(const Key('template-name-cancel')));
      await tester.pumpAndSettle();
      await drain(tester);
    });
  });

  group('إعادة التسمية', () {
    testWidgets('تُحدّث العنوان وتُحفظ فوراً بلا حفظ التخطيط', (tester) async {
      await open(tester);
      await choose(tester, 'editor-file-rename');
      await typeName(tester, 'الاسم الجديد');

      expect(find.text('الاسم الجديد'), findsOneWidget);
      expect(repo.rows.first.name, 'الاسم الجديد');
      expect(repo.saves, isEmpty, reason: 'إعادةُ التسمية لا تحفظ التخطيط');
      await drain(tester);
    });

    testWidgets('لا تمحو شارةَ «غير محفوظ» ولا تعدّل المستند', (tester) async {
      await open(tester);
      await makeDirty(tester);
      await choose(tester, 'editor-file-rename');
      await typeName(tester, 'اسم ثانٍ');

      expect(find.text('● غير محفوظ'), findsOneWidget);
      expect(repo.rows.first.name, 'اسم ثانٍ');
      expect(repo.saves, isEmpty);
      await drain(tester);
    });
  });

  group('التصدير', () {
    testWidgets('قالبٌ محفوظ ⇒ يُصدَّر مباشرةً باسمه', (tester) async {
      await open(tester);
      await choose(tester, 'editor-file-export');

      expect(files.saveCalls, 1);
      expect(files.savedBase, _name);
      expect((jsonDecode(files.savedJson!) as Map)['schemaVersion'], 2);
      expect(find.byKey(const Key('editor-export-save-first')), findsNothing);
      await drain(tester);
    });

    testWidgets('تعديلاتٌ غير محفوظة ⇒ يسأل؛ الإلغاءُ لا يصدّر ولا يحفظ', (
      tester,
    ) async {
      await open(tester);
      await makeDirty(tester);
      await choose(tester, 'editor-file-export');

      expect(find.byKey(const Key('editor-export-save-first')), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();

      expect(files.saveCalls, 0);
      expect(repo.saves, isEmpty);
      expect(find.text('● غير محفوظ'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('«حفظ وتصدير» يحفظ التعديلات ثم يصدّر', (tester) async {
      await open(tester);
      await makeDirty(tester);
      await choose(tester, 'editor-file-export');
      await tester.tap(find.byKey(const Key('editor-export-save-first')));
      await tester.pumpAndSettle();

      expect(repo.saves, hasLength(1));
      expect(files.saveCalls, 1);
      expect(find.text('✓ محفوظ'), findsOneWidget);
      await drain(tester);
    });
  });

  group('الاستيراد', () {
    testWidgets('ينشئ قالباً جديداً ويعرض فتحه؛ «فتحه» يفتحه', (tester) async {
      await open(tester);
      files.toPick = [
        PickedTemplateFile(name: 'a.json', text: _file('مستورد')),
      ];
      await choose(tester, 'editor-file-import');

      expect(repo.names, [_name, 'قالب آخر', 'مستورد']);
      expect(find.text('فتح القالب المستورد؟'), findsOneWidget);
      await tester.tap(find.byKey(const Key('editor-import-open')));
      await tester.pumpAndSettle();

      expect(find.text('مستورد'), findsOneWidget, reason: 'لم يُفتح المستورَد');
      expect(repo.saves, isEmpty, reason: 'لا شيءَ كان غيرَ محفوظ');
      await drain(tester);
    });

    testWidgets('«البقاء هنا» يُبقي المفتوحَ وتعديلاتِه سليمة', (tester) async {
      await open(tester);
      await makeDirty(tester);
      files.toPick = [
        PickedTemplateFile(name: 'a.json', text: _file('مستورد')),
      ];
      await choose(tester, 'editor-file-import');
      await tester.tap(find.byKey(const Key('editor-import-stay')));
      await tester.pumpAndSettle();

      expect(find.text(_name), findsOneWidget);
      expect(find.text('● غير محفوظ'), findsOneWidget);
      expect(repo.saves, isEmpty);
      expect(repo.names, contains('مستورد'));
      await drain(tester);
    });

    testWidgets('تعديلاتٌ غير محفوظة ⇒ «حفظ وفتحه» يحفظ المفتوح قبل الانتقال', (
      tester,
    ) async {
      await open(tester);
      await makeDirty(tester);
      files.toPick = [
        PickedTemplateFile(name: 'a.json', text: _file('مستورد')),
      ];
      await choose(tester, 'editor-file-import');

      expect(find.text('حفظ وفتحه'), findsOneWidget);
      await tester.tap(find.byKey(const Key('editor-import-open')));
      await tester.pumpAndSettle();

      expect(repo.saves, hasLength(1));
      expect(
        repo.saves.single.templateId,
        1,
        reason: 'حُفظ غيرُ القالب المفتوح قبل الانتقال',
      );
      expect(find.text('مستورد'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('ملفٌّ معطوب ⇒ لا قالبَ ولا حوارَ فتح، وإشعارُ خطأ', (
      tester,
    ) async {
      await open(tester);
      files.toPick = [const PickedTemplateFile(name: 'bad.json', text: 'oops')];
      await choose(tester, 'editor-file-import');

      expect(repo.rows, hasLength(2));
      expect(find.text('فتح القالب المستورد؟'), findsNothing);
      expect(find.textContaining('تعذّر الاستيراد'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('إلغاءُ حوار الاختيار لا يفعل شيئاً', (tester) async {
      await open(tester);
      await choose(tester, 'editor-file-import');
      expect(files.pickCalls, 1);
      expect(repo.rows, hasLength(2));
      expect(find.text('فتح القالب المستورد؟'), findsNothing);
      await drain(tester);
    });
  });
}
