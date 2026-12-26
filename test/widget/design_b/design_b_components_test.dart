// عقدُ الأساس المشترك للتصميم B: المقاسات، وعزلُ القديم، وسلامةُ كلّ نمط تخطيطٍ
// من الفيضان عند 1366×768 و1100×700.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/core/theme/picpos_metrics.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/picpos_shell/b/picpos_b.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_data_table.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_dialog.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_kpi_row.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_page_header.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
import 'package:picpos_erp/presentation/picpos_shell/quick_sale_classic_scope.dart';
import 'package:picpos_erp/presentation/pos/widgets/customer_selector_v2.dart';

import '../../helpers/screenshot_fonts.dart';
import 'design_b_demos.dart';

const _windows = TargetPlatformVariant({TargetPlatform.windows});

Widget _app(Widget home, {bool dark = false, Key? key}) => ProviderScope(
  key: key,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: dark ? PicPosTheme.darkTheme : PicPosTheme.lightTheme,
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home,
  ),
);

void _window(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// المساحةُ التي تبقى للشاشة داخل الغلاف: بلا القائمة (٢٠٠) والتبويبات والمسار.
Size _pane(Size window) => Size(window.width - 200, window.height - 63);

double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  setUpAll(loadScreenshotFonts);

  group('المقاسات', () {
    testWidgets('الزرُّ والحقلُ ٣٦ على ويندوز', variant: _windows, (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Column(
              children: [
                ElevatedButton(onPressed: () {}, child: const Text('أ')),
                FilledButton(onPressed: () {}, child: const Text('ب')),
                OutlinedButton(onPressed: () {}, child: const Text('ج')),
                TextButton(onPressed: () {}, child: const Text('د')),
                const TextField(decoration: InputDecoration(hintText: 'هـ')),
              ],
            ),
          ),
        ),
      );
      for (final type in [
        ElevatedButton,
        FilledButton,
        OutlinedButton,
        TextButton,
      ]) {
        expect(tester.getSize(find.byType(type)).height, 36, reason: '$type');
      }
      expect(
        tester.getSize(find.byType(TextField)).height,
        moreOrLessEquals(36, epsilon: 1),
      );
    });

    testWidgets('الترويسةُ ٦٤ وترويسةُ المستند ٤٨', variant: _windows, (
      tester,
    ) async {
      for (final (document, height) in [(false, 64.0), (true, 48.0)]) {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Column(
                children: [
                  PicPosPageHeader(
                    title: 'الأصناف',
                    subtitle: 'إدارة المنتجات والتسعير',
                    icon: PhosphorIconsBold.package,
                    document: document,
                    actions: [
                      FilledButton(onPressed: () {}, child: const Text('حفظ')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        expect(tester.getSize(find.byType(PicPosPageHeader)).height, height);
      }
    });

    testWidgets('المؤشّراتُ سطرٌ واحدٌ ٥٦، وسطران حين تضيق الخليّة', (
      tester,
    ) async {
      final row = PicPosKpiRow(
        kpis: [
          for (var i = 0; i < 4; i++)
            const PicPosKpi(
              label: 'المبيعات',
              value: '1,204.500',
              icon: PhosphorIconsBold.coins,
              tint: AppColors.success,
            ),
        ],
      );
      for (final (width, height) in [(1100.0, 56.0), (300.0, 120.0)]) {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(width: width, child: row),
              ),
            ),
          ),
        );
        expect(tester.getSize(find.byType(PicPosKpiRow)).height, height);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('عزلُ البيع السريع', () {
    testWidgets('ما تحت الغلاف وما يُفتح منه بالقديم، وما خارجه بـB', (
      tester,
    ) async {
      _window(tester, const Size(1366, 768));
      late BuildContext inside, outside;
      await tester.pumpWidget(
        _app(
          dark: true,
          Scaffold(
            body: Column(
              children: [
                Builder(
                  builder: (c) {
                    outside = c;
                    return const SizedBox();
                  },
                ),
                QuickSaleClassicScope(
                  child: Builder(
                    builder: (c) {
                      inside = c;
                      return const SizedBox();
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(PicPosMetrics.of(inside).isClassic, isTrue);
      expect(inside.picposMuted, AppColors.textMutedDark);
      expect(PicPosMetrics.of(outside).isClassic, isFalse);
      expect(outside.picposMuted, const Color(0xFF94A3B8));

      Future<double> dialogWidth(BuildContext from) async {
        showDialog<void>(
          context: from,
          builder: (_) => const PicPosDialog(
            icon: PhosphorIconsBold.info,
            title: 'سند قبض',
            body: [SizedBox(width: 2000, height: 20)],
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester
            .getSize(
              find
                  .ancestor(
                    of: find.text('سند قبض'),
                    matching: find.byType(Container),
                  )
                  .last,
            )
            .width;
        Navigator.of(from).pop();
        await tester.pumpAndSettle();
        return surface;
      }

      expect(await dialogWidth(inside), 760);
      expect(await dialogWidth(outside), 480);
    });

    testWidgets('قائمةُ اختيار العميل العائمةُ تحمل ثيمَ البيع القديم', (tester) async {
      _window(tester, const Size(1366, 768));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            allCustomersProvider.overrideWith((ref) => Stream.value(const [])),
            currentUserPermissionsProvider.overrideWith(
              (ref) async => const ['system_admin'],
            ),
          ],
          child: MaterialApp(
            theme: PicPosTheme.lightTheme,
            home: const QuickSaleClassicScope(
              child: Scaffold(body: CustomerSelectorV2()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'س');
      await tester.pumpAndSettle();
      final add = find.text('إضافة عميل جديد');
      expect(add, findsOneWidget);
      expect(PicPosMetrics.of(tester.element(add)).isClassic, isTrue);
    });

    test('كلُّ موضعٍ يبني شاشةَ بيعٍ يلفّها بـQuickSaleClassicScope', () {
      final sites = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final source = f.readAsStringSync();
        for (final m in RegExp(
          r'(PicPosPosScreen|TablesPicposScreen|TablePosScreen)\(',
        ).allMatches(source)) {
          final before = source.substring(0, m.start);
          // تعريفُ الصنف نفسِه وبانيه ليسا موضعَ بناء.
          if (RegExp(r'const $').hasMatch(before) &&
              source.contains('class ${m[1]} ')) {
            continue;
          }
          final wrapped = RegExp(
            r'QuickSaleClassicScope\(\s*child:\s*(?:const )?$',
          ).hasMatch(before);
          sites.add('${f.path}: ${m[1]} ${wrapped ? 'ok' : 'مكشوف'}');
        }
      }
      expect(sites, hasLength(6), reason: sites.join('\n'));
      expect(sites.where((s) => s.endsWith('مكشوف')), isEmpty);
    });
  });

  group('أنماطُ التخطيط بلا فيضان', () {
    for (final MapEntry(key: name, value: demo) in designBDemos.entries) {
      testWidgets(name, variant: _windows, (tester) async {
        for (final window in const [Size(1366, 768), Size(1100, 700)]) {
          for (final dark in [false, true]) {
            _window(tester, _pane(window));
            await tester.pumpWidget(
              _app(KeyedSubtree(key: UniqueKey(), child: demo()), dark: dark),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$window $dark');
          }
        }
      });
    }

    testWidgets('B1: اللوحةُ ٤٠٠ وتضيق إلى ٣٦٠ ولا تختفي، وأفعالُها ظاهرة', (
      tester,
    ) async {
      for (final (window, width) in const [
        (Size(1366, 768), 400.0),
        (Size(1100, 700), 360.0),
      ]) {
        _window(tester, _pane(window));
        await tester.pumpWidget(_app(designBDemos['B1_split']!()));
        await tester.pumpAndSettle();
        final panel = tester.getRect(find.byType(PicPosDetailPanel));
        expect(panel.width, width);
        // العربيّة: اللوحةُ في نهاية السطر = يساراً.
        expect(panel.left, 16);
        final delete = tester.getRect(find.text('حذف'));
        expect(delete.bottom, lessThan(panel.bottom));
      }
    });

    testWidgets('B4: الشريطُ ١٠٠ داخل النافذة والبنودُ وحدَها تتمرّر', (
      tester,
    ) async {
      _window(tester, _pane(const Size(1100, 700)));
      await tester.pumpWidget(_app(designBDemos['B4_document']!()));
      await tester.pumpAndSettle();
      final bar = find.byType(PicPosDocumentBar);
      final before = tester.getRect(bar);
      expect(before.height, 100);
      expect(before.bottom, lessThanOrEqualTo(700 - 63));
      await tester.drag(
        find.byType(PicPosDataTable),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(bar), before);
    });
  });

  testWidgets('الجدولُ المحدودُ الارتفاع: الرأسُ والمجموعُ ثابتان عند التمرير', (
    tester,
  ) async {
    _window(tester, const Size(900, 500));
    await tester.pumpWidget(_app(Scaffold(body: demoTable(rows: 60))));
    final head = tester.getRect(find.text('الرصيد'));
    final total = tester.getRect(find.text('المجموع'));
    expect(total.bottom, lessThan(500));
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('أرز بسمتي طويل الحبة 1'), findsNothing);
    expect(tester.getRect(find.text('الرصيد')), head);
    expect(tester.getRect(find.text('المجموع')), total);
  });

  group('عائلاتُ الحوار', () {
    Widget dialog(BuildContext c) => PicPosDialog(
      icon: PhosphorIconsBold.info,
      title: 'سند قبض',
      onCancel: () => Navigator.pop(c),
      primaryAction: PicPosDialogAction(label: 'حفظ', onPressed: () {}),
      body: const [Text('الجسم')],
    );
    Finder surface() => find.byType(PicPosDialog);

    testWidgets('الورقةُ الجانبيّة: نهايةُ السطر بكامل الارتفاع، وتذييلُها أسفلَها', (
      tester,
    ) async {
      _window(tester, const Size(1366, 768));
      late BuildContext ctx;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold();
            },
          ),
        ),
      );
      showPicPosSideSheet<void>(ctx, builder: dialog);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(surface()),
        const Rect.fromLTWH(0, 0, 420, 768),
      );
      expect(tester.getRect(find.text('حفظ')).bottom, greaterThan(720));
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(surface(), findsNothing);
    });

    testWidgets('الملاصق: تحت زرّه، وفوقه قربَ أسفل النافذة، ولا يخرج منها', (
      tester,
    ) async {
      _window(tester, const Size(1100, 700));
      for (final alignment in [Alignment.topLeft, Alignment.bottomRight]) {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Align(
                alignment: alignment,
                child: Builder(
                  builder: (button) => OutlinedButton(
                    onPressed: () =>
                        showPicPosAnchoredDialog<void>(button, builder: dialog),
                    child: const Text('حذف'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();
        final button = tester.getRect(find.byType(OutlinedButton).first);
        final box = tester.getRect(surface());
        expect(box.width, 380);
        expect(
          alignment == Alignment.topLeft
              ? box.top >= button.bottom
              : box.bottom <= button.top,
          isTrue,
          reason: '$alignment: $button $box',
        );
        expect(
          (Offset.zero & const Size(1100, 700)).expandToInclude(box),
          Offset.zero & const Size(1100, 700),
        );
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('السؤالُ يحلّ محلَّ الأزرار داخل الحوار', (tester) async {
      _window(tester, const Size(1366, 768));
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: PicPosDialog(
              icon: PhosphorIconsBold.info,
              title: 'سند قبض',
              primaryAction: PicPosDialogAction(label: 'حفظ', onPressed: () {}),
              body: const [Text('الجسم')],
              ask: PicPosDialogAsk(
                title: 'ترك السند؟',
                message: 'سيضيع ما كُتب.',
                actions: [
                  OutlinedButton(onPressed: () {}, child: const Text('البقاء')),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('البقاء'), findsOneWidget);
      expect(find.text('حفظ'), findsNothing);
    });
  });

  testWidgets('السالبُ: الإشارةُ يسارَ الرقم داخل العربيّة', (tester) async {
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: PicPosLedgerLines(lines: [PicPosLedgerLine('الفرق', '−35')]),
        ),
      ),
    );
    final text = tester.renderObject<RenderParagraph>(
      find.textContaining('35', findRichText: true),
    );
    final plain = text.text.toPlainText();
    double x(String char) {
      final i = plain.indexOf(char);
      return text
          .getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          )
          .first
          .left;
    }

    expect(x('−'), lessThan(x('3')));
  });

  testWidgets('حبرُ الحالة مقروءٌ (≥ ٤٫٥:١) على البطاقة وعلى أرضيّته', (
    tester,
  ) async {
    for (final dark in [false, true]) {
      late BuildContext c;
      await tester.pumpWidget(
        _app(
          key: UniqueKey(),
          dark: dark,
          Builder(
            builder: (context) {
              c = context;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final tone in PicPosTone.values) {
        final ink = c.picposInk(tone);
        final fill = Color.alphaBlend(c.picposToneFill(tone), c.picposCard);
        expect(_ratio(ink, c.picposCard), greaterThan(4.5), reason: '$tone');
        expect(_ratio(ink, fill), greaterThan(4.5), reason: '$tone $dark');
      }
    }
  });
}