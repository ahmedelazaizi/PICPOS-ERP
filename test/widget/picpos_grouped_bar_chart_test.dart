// test/widget/picpos_grouped_bar_chart_test.dart
//
// المخطّطُ المجمَّع (CustomPaint): تلميحٌ عند المرور بالفأرة يعرض الفئةَ وقيمتَي
// السلسلتين، ويراعي الاتّجاه (في RTL الأقدمُ يمينَ الأحدث)، ولا يفيض عند
// العروض الضيّقة ويقبل القيمَ السالبة والقائمةَ الفارغة.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_grouped_bar_chart.dart';

const _groups = [
  PicPosBarGroup(label: '2026-09', a: 5000, b: 2000),
  PicPosBarGroup(label: '2026-10', a: 15000, b: 4000),
  PicPosBarGroup(label: '2026-11', a: 22000, b: -1000),
];

Widget _host({
  required TextDirection dir,
  List<PicPosBarGroup> groups = _groups,
  double width = 600,
}) =>
    MaterialApp(
      home: Directionality(
        textDirection: dir,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: PicPosGroupedBarChart(
                groups: groups,
                labelA: 'المبيعات',
                labelB: 'الربح',
                colorA: Colors.blue,
                colorB: Colors.green,
                format: (v) => 'v${v.toInt()}',
              ),
            ),
          ),
        ),
      ),
    );

Future<TestGesture> _mouse(WidgetTester tester) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: Offset.zero);
  addTearDown(g.removePointer);
  return g;
}

void main() {
  testWidgets('LTR: المرورُ بأوّل فئةٍ يُظهر تلميحَها وقيمتَيها', (tester) async {
    await tester.pumpWidget(_host(dir: TextDirection.ltr));
    final g = await _mouse(tester);
    expect(find.text('2026-09'), findsNothing);

    final rect = tester.getRect(find.byType(PicPosGroupedBarChart));
    // محورُ القيم ٥٦ على اليسار؛ أوّلُ فئةٍ أقصى اليسار من المساحة المرسومة.
    await g.moveTo(Offset(rect.left + 56 + 20, rect.center.dy));
    await tester.pump();

    expect(find.text('2026-09'), findsOneWidget);
    expect(find.text('v5000'), findsOneWidget);
    expect(find.text('v2000'), findsOneWidget);
    expect(find.text('المبيعات'), findsOneWidget);

    await g.moveTo(const Offset(2, 2)); // خارج المخطّط
    await tester.pump();
    expect(find.text('2026-09'), findsNothing);
  });

  testWidgets('RTL: الأقدمُ يمينَ الأحدث (المرورُ بأقصى اليمين = أقدم شهر)',
      (tester) async {
    await tester.pumpWidget(_host(dir: TextDirection.rtl));
    final g = await _mouse(tester);
    final rect = tester.getRect(find.byType(PicPosGroupedBarChart));

    await g.moveTo(Offset(rect.right - 56 - 20, rect.center.dy));
    await tester.pump();
    expect(find.text('2026-09'), findsOneWidget, reason: 'أقصى اليمين = الأقدم');
    expect(find.text('2026-11'), findsNothing);

    // ومحورُ القيم في RTL على اليمين فأقصى اليسار هو الأحدث.
    await g.moveTo(Offset(rect.left + 20, rect.center.dy));
    await tester.pump();
    expect(find.text('2026-11'), findsOneWidget);
    expect(find.text('v-1000'), findsOneWidget, reason: 'القيمةُ السالبة تُعرَض');
  });

  testWidgets('عرضٌ ضيّقٌ وقائمةٌ فارغةٌ: بلا استثناء', (tester) async {
    await tester.pumpWidget(_host(dir: TextDirection.rtl, width: 140));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(_host(dir: TextDirection.ltr, groups: const []));
    final g = await _mouse(tester);
    await g.moveTo(tester.getCenter(find.byType(PicPosGroupedBarChart)));
    await tester.pump();
    expect(find.byType(PicPosGroupedBarChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
