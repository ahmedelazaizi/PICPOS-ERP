// The colour picker (8 swatches, custom hex, thermal note + grayscale) and its
// use in the ready-design gallery (swatch row → the design installs recoloured).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/ready_gallery_providers.dart';
import 'package:picpos_erp/domain/models/picpos_template_card.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/domain/printing/template_theme_palette.dart';
import 'package:picpos_erp/presentation/picpos_shell/template_theme_picker.dart';
import 'package:picpos_erp/presentation/template_library_picpos/widgets/ready_gallery_sheet.dart';

Future<void> _pumpPicker(
  WidgetTester tester, {
  String? accent,
  bool thermal = false,
  bool grayscale = false,
  required ValueChanged<String?> onAccent,
  ValueChanged<bool>? onGrayscale,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TemplateThemePicker(
            accent: accent,
            thermal: thermal,
            grayscale: grayscale,
            onAccent: onAccent,
            onGrayscale: onGrayscale,
            showDefault: true,
          ),
        ),
      ),
    ),
  );
}

class _Service implements ReadyGalleryService {
  final choices = <ReadyThemeChoice?>[];
  final installChoices = <ReadyThemeChoice?>[];

  @override
  Future<List<ReadyDesign>> designs({ReadyThemeChoice? choice}) async {
    choices.add(choice);
    return [
      for (final (id, paper) in [('a4_modern', 'A4'), ('mm80_modern', '80mm')])
        ReadyDesign(
          id: id,
          name: id,
          paper: paper,
          style: 'modern',
          styleName: 'عصري',
          documentType: 'sales_invoice',
          thumbnail: TemplateThumbnail.empty,
          themable: true,
        ),
    ];
  }

  @override
  Future<int> install(String designId, {ReadyThemeChoice? choice}) async {
    installChoices.add(choice);
    return 5;
  }

  @override
  Future<int> activate({
    required int templateId,
    required String documentType,
  }) async => 0;
}

void main() {
  group('picker', () {
    testWidgets('eight curated swatches; tapping one reports its hex', (
      tester,
    ) async {
      String? picked;
      await _pumpPicker(tester, onAccent: (v) => picked = v);

      expect(kThemePalette, hasLength(8));
      for (final s in kThemePalette) {
        expect(find.byKey(Key('theme-swatch-${s.hex}')), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('theme-swatch-#1E3A5F')));
      expect(picked, '#1E3A5F');
    });

    testWidgets('the selected swatch shows a check mark', (tester) async {
      await _pumpPicker(tester, accent: '#15803D', onAccent: (_) {});
      expect(
        find.descendant(
          of: find.byKey(const Key('theme-swatch-#15803D')),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('the default chip resets to null', (tester) async {
      String? picked = '#000000';
      await _pumpPicker(tester, accent: '#15803D', onAccent: (v) => picked = v);
      await tester.tap(find.byKey(const Key('theme-default')));
      expect(picked, isNull);
    });

    testWidgets('an invalid custom hex shows an error and applies nothing', (
      tester,
    ) async {
      final applied = <String?>[];
      await _pumpPicker(tester, onAccent: applied.add);

      await tester.enterText(find.byKey(const Key('theme-hex-field')), '#12G');
      await tester.tap(find.byKey(const Key('theme-hex-apply')));
      await tester.pump();

      expect(applied, isEmpty);
      expect(find.textContaining('لون غير صالح'), findsOneWidget);
    });

    testWidgets('a valid custom hex is normalised and applied', (tester) async {
      final applied = <String?>[];
      await _pumpPicker(tester, onAccent: applied.add);

      await tester.enterText(
        find.byKey(const Key('theme-hex-field')),
        'ab12cd',
      );
      await tester.tap(find.byKey(const Key('theme-hex-apply')));
      await tester.pump();

      expect(applied, ['#AB12CD']);
      expect(find.textContaining('لون غير صالح'), findsNothing);
    });

    testWidgets('sheet paper shows neither the thermal note nor grayscale', (
      tester,
    ) async {
      await _pumpPicker(tester, onAccent: (_) {});
      expect(find.byKey(const Key('theme-thermal-note')), findsNothing);
      expect(find.byKey(const Key('theme-grayscale')), findsNothing);
    });

    testWidgets('thermal paper: note shown and grayscale is one tap', (
      tester,
    ) async {
      bool? gray;
      await _pumpPicker(
        tester,
        thermal: true,
        onAccent: (_) {},
        onGrayscale: (v) => gray = v,
      );
      expect(
        find.text('يُنصح بالأسود/الرمادي على الطابعات الحرارية'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('theme-grayscale')));
      expect(gray, isTrue);
    });
  });

  group('gallery colour row', () {
    Future<_Service> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final service = _Service();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [readyGalleryServiceProvider.overrideWithValue(service)],
          child: const MaterialApp(
            locale: Locale('ar'),
            home: Scaffold(body: Dialog(child: ReadyGallerySheet())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('the swatch row sits on top and re-renders the cards', (
      tester,
    ) async {
      final service = await open(tester);
      expect(find.byKey(const Key('theme-swatch-#9F1239')), findsOneWidget);
      expect(service.choices.last, const ReadyThemeChoice());

      await tester.tap(find.byKey(const Key('theme-swatch-#9F1239')));
      await tester.pumpAndSettle();

      expect(service.choices.last, const ReadyThemeChoice(accent: '#9F1239'));
    });

    testWidgets('«استخدم» installs the design with the chosen colour', (
      tester,
    ) async {
      final service = await open(tester);
      await tester.tap(find.byKey(const Key('theme-swatch-#1D4ED8')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ready-use-a4_modern')));
      await tester.pumpAndSettle();

      expect(service.installChoices, [
        const ReadyThemeChoice(accent: '#1D4ED8'),
      ]);
    });

    testWidgets('thermal papers add the note and the grayscale option', (
      tester,
    ) async {
      final service = await open(tester);
      expect(find.byKey(const Key('theme-grayscale')), findsNothing);

      await tester.tap(find.byKey(const Key('ready-filter-paper-80mm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('theme-thermal-note')), findsOneWidget);

      await tester.tap(find.byKey(const Key('theme-grayscale')));
      await tester.pumpAndSettle();
      expect(service.choices.last, const ReadyThemeChoice(grayscale: true));
    });
  });
}
