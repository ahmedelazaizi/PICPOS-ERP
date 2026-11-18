import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
}

Widget _app(Widget home, {Brightness b = Brightness.light, double kb = 0}) =>
    MaterialApp(
      theme: buildPicPosTheme(b),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          viewInsets: EdgeInsets.only(bottom: kb),
        ),
        child: child!,
      ),
      home: home,
    );

void main() {
  group('DS-4 shared theme', () {
    test('TextButton has a 48 dp minimum height', () {
      for (final b in Brightness.values) {
        final min = buildPicPosTheme(b).textButtonTheme.style!.minimumSize!
            .resolve({});
        expect(min!.height, greaterThanOrEqualTo(48), reason: '$b');
      }
    });

    test('NavigationBar is 64 dp high with caption-sized labels', () {
      for (final b in Brightness.values) {
        final nb = buildPicPosTheme(b).navigationBarTheme;
        expect(nb.height, 64, reason: '$b');
        final label = nb.labelTextStyle!.resolve({})!;
        expect(label.fontSize, greaterThanOrEqualTo(12));
        expect(label.fontWeight, FontWeight.w700);
      }
    });

    test('dark error container uses the dark surface tokens', () {
      final l = buildPicPosTheme(Brightness.light).colorScheme;
      final d = buildPicPosTheme(Brightness.dark).colorScheme;
      expect(l.errorContainer, PicPosTokens.errorSurface);
      expect(d.errorContainer, PicPosTokens.errorSurfaceDark);
      for (final cs in [l, d]) {
        expect(
          _contrast(cs.onErrorContainer, cs.errorContainer),
          greaterThanOrEqualTo(4.5),
          reason: '${cs.brightness}',
        );
      }
    });

    test('dark header gradient and pay fill keep white text legible', () {
      for (final c in [
        ...PicPosGradients.headerDark.colors,
        PicPosTokens.successStrong,
      ]) {
        expect(_contrast(Colors.white, c), greaterThanOrEqualTo(4.5));
      }
      expect(
        _contrast(
          PicPosTokens.onWarningSurfaceDark,
          PicPosTokens.warningSurfaceDark,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('rendered TextButton is at least 48 high', (tester) async {
      await tester.pumpWidget(
        _app(Scaffold(body: Center(child: TextButton(onPressed: () {}, child: const Text('x'))))),
      );
      final box = tester.getSize(find.byType(TextButton));
      expect(box.height, greaterThanOrEqualTo(48));
    });
  });

  group('PicPosBlock', () {
    testWidgets('title is 14 and subtitle 12', (tester) async {
      await tester.pumpWidget(
        _app(const Scaffold(body: PicPosBlock(title: 'T', subtitle: 'S', child: SizedBox()))),
      );
      expect(tester.widget<Text>(find.text('T')).style!.fontSize, 14);
      expect(tester.widget<Text>(find.text('S')).style!.fontSize, 12);
    });
  });

  group('PicPosDataList touch rows', () {
    final cols = [
      PicPosColumn<String>(label: 'A', value: (r) => r),
      PicPosColumn<String>(label: 'B', value: (r) => r, numeric: true),
    ];
    for (final width in [400.0, 700.0]) {
      testWidgets('tappable rows >= 48 at $width', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        String? tapped;
        await tester.pumpWidget(
          _app(Scaffold(
            body: SingleChildScrollView(
              child: PicPosDataList<String>(
                columns: cols,
                rows: const ['r1'],
                onTap: (r) => tapped = r,
              ),
            ),
          )),
        );
        final row = find.ancestor(
          of: find.text('r1').first,
          matching: find.byType(InkWell),
        );
        expect(tester.getSize(row.first).height, greaterThanOrEqualTo(48));
        await tester.tap(find.text('r1').first);
        expect(tapped, 'r1');
      });
    }
  });

  group('PicPosAdaptiveScaffold keyboard', () {
    const dests = [
      PicPosDestination(icon: Icons.home, label: 'A'),
      PicPosDestination(icon: Icons.check, label: 'B'),
    ];
    Widget scaffold({required Widget body}) => PicPosAdaptiveScaffold(
      destinations: dests,
      selectedIndex: 0,
      onSelected: (_) {},
      body: body,
    );

    testWidgets('bar is shown without keyboard at height 64', (tester) async {
      tester.view.physicalSize = const Size(411, 891);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(scaffold(body: const SizedBox.expand())));
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.getSize(find.byType(NavigationBar)).height, 64);
    });

    testWidgets('bar hides with keyboard but body state survives', (tester) async {
      tester.view.physicalSize = const Size(411, 891);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final field = GlobalKey();
      final body = TextField(key: field);
      await tester.pumpWidget(_app(scaffold(body: body)));
      final before = tester.element(find.byKey(field));
      await tester.pumpWidget(_app(scaffold(body: body), kb: 260));
      expect(find.byType(NavigationBar), findsNothing);
      expect(
        find.byType(NavigationBar, skipOffstage: false),
        findsOneWidget,
        reason: 'kept in tree (maintainState)',
      );
      expect(tester.element(find.byKey(field)), same(before));
      await tester.pumpWidget(_app(scaffold(body: body)));
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tablet rail is unaffected by keyboard', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(scaffold(body: const SizedBox.expand()), kb: 260),
      );
      expect(find.byType(NavigationRail), findsOneWidget);
    });
  });
}
