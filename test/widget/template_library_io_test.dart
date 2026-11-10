// مكتبةُ النماذج: إعادةُ التسمية · التصدير · الاستيراد من لوحة التفاصيل
// وشريط الأعلى. الملفّاتُ زائفةٌ (لا حوارَ نظام) والمستودعُ في الذاكرة.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/data/providers/template_io_providers.dart';
import 'package:picpos_erp/data/providers/template_library_providers.dart';
import 'package:picpos_erp/domain/models/picpos_template_card.dart';
import 'package:picpos_erp/presentation/template_library_picpos/screens/template_library_picpos_screen.dart';
import 'package:picpos_erp/presentation/template_library_picpos/widgets/template_gallery_card.dart';
import 'package:picpos_erp/services/template_io/template_file_service.dart';

import '../helpers/fake_template_io.dart';

String _file(String name, {String category = 'invoice'}) => jsonEncode({
  'schemaVersion': 2,
  'name': name,
  'templateCategory': category,
  'elements': <Object>[],
});

void main() {
  late FakeTemplateRepo repo;
  late FakeTemplateFiles files;

  Future<void> open(WidgetTester tester, {double width = 1280}) async {
    repo = FakeTemplateRepo(['فاتورة أ', 'فاتورة ب']);
    files = FakeTemplateFiles();
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          invoiceTemplatesRepositoryProvider.overrideWithValue(repo),
          templateFileServiceProvider.overrideWithValue(files),
          templateCardsProvider.overrideWith((ref) async {
            ref.watch(templateLibraryRefreshProvider);
            return [
              for (final r in repo.rows)
                TemplateCard(
                  id: r.id,
                  name: r.name,
                  type: r.type,
                  category: r.templateCategory,
                  paperWidthMm: r.paperWidth,
                  paperHeightMm: r.paperHeight,
                  paperLabel: 'A4',
                  elementCount: 1,
                  columnCount: 0,
                  layoutVersion: 2,
                  isDefault: false,
                ),
            ];
          }),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          home: TemplateLibraryPicposScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// الإشعارُ يعيش بمؤقّتٍ حيّ — يُستهلك قبل تفكيك الشجرة.
  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  group('الأزرار ظاهرةٌ ومفتاحُها', () {
    for (final w in [1024.0, 1280.0]) {
      testWidgets(
        'عند ${w.toInt()}px: استيراد وقالب جديد في الأعلى، وإعادة تسمية وتصدير في اللوحة',
        (tester) async {
          await open(tester, width: w);
          expect(
            find.byKey(const Key('library-import-template')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('library-new-template')), findsOneWidget);
          expect(find.byKey(const Key('library-rename')), findsOneWidget);
          expect(find.byKey(const Key('library-export')), findsOneWidget);
          expect(find.text('استيراد قالب'), findsOneWidget);
          expect(find.text('إعادة تسمية'), findsOneWidget);
          expect(find.text('تصدير'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await drain(tester);
        },
      );
    }
  });

  group('إعادة التسمية', () {
    testWidgets('الحوارُ يُملأ بالاسم الحاليّ ويُحفظ الجديدُ مشذَّباً فوراً', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('library-rename')));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.byKey(const Key('template-name-field')),
      );
      expect(field.controller!.text, 'فاتورة أ');

      await tester.enterText(
        find.byKey(const Key('template-name-field')),
        '  اسم مُعاد  ',
      );
      await tester.tap(find.byKey(const Key('template-name-confirm')));
      await tester.pumpAndSettle();

      expect(repo.rows.first.name, 'اسم مُعاد');
      expect(find.byKey(const Key('template-name-field')), findsNothing);
      expect(
        find.text('اسم مُعاد'),
        findsWidgets,
        reason: 'البطاقةُ/اللوحةُ لم تعكس الاسمَ الجديد',
      );
      expect(find.text('فاتورة أ'), findsNothing);
      await drain(tester);
    });

    testWidgets('الفارغُ يُرفض والحوارُ يبقى والاسمُ لا يتغيّر', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('library-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('template-name-field')),
        '   ',
      );
      await tester.tap(find.byKey(const Key('template-name-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('اسم القالب مطلوب.'), findsOneWidget);
      expect(find.byKey(const Key('template-name-field')), findsOneWidget);
      expect(repo.rows.first.name, 'فاتورة أ');
      await drain(tester);
    });

    testWidgets('اسمُ قالبٍ آخرَ يُرفض برسالة', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('library-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('template-name-field')),
        'فاتورة ب',
      );
      await tester.tap(find.byKey(const Key('template-name-confirm')));
      await tester.pumpAndSettle();

      expect(find.textContaining('يوجد قالبٌ آخر'), findsOneWidget);
      expect(repo.rows.first.name, 'فاتورة أ');
      await drain(tester);
    });

    testWidgets('الإلغاءُ لا يغيّر شيئاً', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('library-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('template-name-field')), 'x');
      await tester.tap(find.byKey(const Key('template-name-cancel')));
      await tester.pumpAndSettle();
      expect(repo.names, ['فاتورة أ', 'فاتورة ب']);
      await drain(tester);
    });
  });

  group('التصدير', () {
    testWidgets('يستدعي خدمة الملفّات بالاسم الافتراضيّ وبمحتوى schemaVersion', (
      tester,
    ) async {
      await open(tester);
      // الإجراءاتُ في آخر ListView اللوحة — تُمرَّر إلى الظهور كما يفعل المستخدم.
      await tester.ensureVisible(find.byKey(const Key('library-export')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('library-export')));
      await tester.pumpAndSettle();

      expect(files.saveCalls, 1);
      expect(files.savedBase, 'فاتورة أ');
      final data = jsonDecode(files.savedJson!) as Map<String, dynamic>;
      expect(data['schemaVersion'], 2);
      expect(data['name'], 'فاتورة أ');
      expect(find.textContaining('صُدِّر'), findsOneWidget);
      await drain(tester);
    });
  });

  group('الاستيراد', () {
    testWidgets(
      'ملفّان صالحان ⇒ بطاقتان جديدتان والأوّلُ محدَّد وإشعارٌ بالعدد',
      (tester) async {
        await open(tester);
        final before = tester
            .widgetList(find.byType(TemplateGalleryCard))
            .length;
        files.toPick = [
          PickedTemplateFile(name: 'a.json', text: _file('مستورد 1')),
          PickedTemplateFile(name: 'b.json', text: _file('مستورد 2')),
        ];

        await tester.tap(find.byKey(const Key('library-import-template')));
        await tester.pumpAndSettle();

        expect(files.pickCalls, 1);
        expect(repo.names, ['فاتورة أ', 'فاتورة ب', 'مستورد 1', 'مستورد 2']);
        expect(
          tester.widgetList(find.byType(TemplateGalleryCard)).length,
          before + 2,
        );
        expect(find.text('تم استيراد 2 قالب'), findsOneWidget);
        // الأوّلُ المستورَدُ صار المحدَّدَ — اسمُه في عنوان لوحة التفاصيل.
        final selected = tester.widget<TemplateGalleryCard>(
          find.byWidgetPredicate((w) => w is TemplateGalleryCard && w.selected),
        );
        expect(selected.card.name, 'مستورد 1');
        await drain(tester);
      },
    );

    testWidgets('اسمٌ موجود ⇒ « (2)» ولا يُستبدل الأصل', (tester) async {
      await open(tester);
      files.toPick = [
        PickedTemplateFile(name: 'a.json', text: _file('فاتورة أ')),
      ];
      await tester.tap(find.byKey(const Key('library-import-template')));
      await tester.pumpAndSettle();

      expect(repo.names, ['فاتورة أ', 'فاتورة ب', 'فاتورة أ (2)']);
      await drain(tester);
    });

    testWidgets('كلُّها معطوبة ⇒ لا بطاقةَ جديدة وإشعارُ خطأ بالسبب', (
      tester,
    ) async {
      await open(tester);
      files.toPick = [
        const PickedTemplateFile(name: 'bad.json', text: '{broken'),
      ];
      await tester.tap(find.byKey(const Key('library-import-template')));
      await tester.pumpAndSettle();

      expect(repo.names, ['فاتورة أ', 'فاتورة ب']);
      expect(find.textContaining('تعذّر الاستيراد'), findsOneWidget);
      expect(find.textContaining('تالف'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('دفعةٌ مختلطة ⇒ يُستورد الصالحُ ويُعرض حوارُ الأخطاء', (
      tester,
    ) async {
      await open(tester);
      files.toPick = [
        PickedTemplateFile(name: 'ok.json', text: _file('جيد')),
        PickedTemplateFile(
          name: 'new.json',
          text: jsonEncode({'schemaVersion': 5, 'name': 'x', 'elements': []}),
        ),
      ];
      await tester.tap(find.byKey(const Key('library-import-template')));
      await tester.pumpAndSettle();

      expect(repo.names.last, 'جيد');
      expect(find.text('تعذّر استيراد بعض الملفات'), findsOneWidget);
      expect(find.textContaining('new.json'), findsOneWidget);
      expect(find.textContaining('أحدث'), findsOneWidget);
      await tester.tap(find.text('حسناً'));
      await tester.pumpAndSettle();
      await drain(tester);
    });

    testWidgets('إلغاءُ حوار الاختيار لا يفعل شيئاً', (tester) async {
      await open(tester);
      files.toPick = const [];
      await tester.tap(find.byKey(const Key('library-import-template')));
      await tester.pumpAndSettle();
      expect(files.pickCalls, 1);
      expect(repo.names, ['فاتورة أ', 'فاتورة ب']);
      await drain(tester);
    });

    testWidgets('ملصقٌ مستورَد ينقل المرشِّح إلى الملصقات فيظهر', (
      tester,
    ) async {
      await open(tester);
      files.toPick = [
        PickedTemplateFile(
          name: 'l.json',
          text: _file('ملصق مستورد', category: 'barcode'),
        ),
      ];
      await tester.tap(find.byKey(const Key('library-import-template')));
      await tester.pumpAndSettle();

      expect(find.text('ملصق مستورد'), findsWidgets);
      await drain(tester);
    });
  });
}
