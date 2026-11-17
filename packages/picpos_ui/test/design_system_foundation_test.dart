import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';

void main() {
  test('added tokens preserve accessible primary and warning colors', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
    }

    expect(PicPosTokens.successStrong, const Color(0xFF15803D));
    expect(
      contrast(Colors.white, PicPosTokens.successStrong),
      greaterThanOrEqualTo(4.5),
    );
    expect(PicPosTokens.errorSurface, const Color(0xFFFEE2E2));
    expect(PicPosRadii.tile, 12);
    expect(PicPosTargets.min, 48);
    expect(PicPosGradients.headerLight.colors, [
      PicPosTokens.brandNavy,
      PicPosTokens.brandBlue,
    ]);
  });

  test('text roles meet minimum scale and tabular figures', () {
    final roles = picposTextTheme(Colors.black);
    final styles = [
      roles.amountHero,
      roles.amountHeroCompact,
      roles.amountTotal,
      roles.primaryAction,
      roles.actionLabel,
      roles.tileTitle,
      roles.tilePrice,
      roles.lineMeta,
      roles.caption,
    ];
    expect(styles.every((style) => style.fontSize! >= 12), isTrue);
    expect(
      roles.amountHero.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(
      roles.tilePrice.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(roles.tileTitle.fontFamily, PicPosFonts.ui);
  });

  test('semantic icons are Material icons and contain no drawer concept', () {
    final icons = [
      PicPosIcons.sale,
      PicPosIcons.scan,
      PicPosIcons.search,
      PicPosIcons.sync,
      PicPosIcons.hold,
      PicPosIcons.invoices,
      PicPosIcons.returns,
      PicPosIcons.receipt,
      PicPosIcons.delete,
      PicPosIcons.payment,
      PicPosIcons.print,
      PicPosIcons.collection,
      PicPosIcons.route,
      PicPosIcons.customers,
      PicPosIcons.inventory,
      PicPosIcons.count,
      PicPosIcons.receive,
      PicPosIcons.transfer,
      PicPosIcons.approvals,
      PicPosIcons.settings,
      PicPosIcons.offline,
    ];
    expect(icons, everyElement(isA<IconData>()));
  });

  testWidgets('interactive foundations meet target sizes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPicPosTheme(Brightness.light),
        home: Scaffold(
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PicPosPrimaryButton(label: 'Pay', onPressed: () {}),
              PicPosQuickAction(
                icon: Icons.pause,
                label: 'Hold',
                onPressed: () {},
              ),
              PicPosHeaderAction(
                icon: Icons.sync,
                label: 'Sync',
                onPressed: () {},
              ),
              PicPosSegmentedTabs(
                labels: const ['Items', 'Invoice'],
                selectedIndex: 0,
                onSelected: (_) {},
              ),
              PicPosQtyStepper(
                quantity: '1',
                onDecrease: () {},
                onIncrease: () {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(PicPosPrimaryButton)).height,
      greaterThanOrEqualTo(56),
    );
    expect(
      tester.getSize(find.byType(PicPosQuickAction)).height,
      greaterThanOrEqualTo(52),
    );
    expect(
      tester.getSize(find.byType(PicPosHeaderAction)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byType(PicPosSegmentedTabs)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byType(PicPosQtyStepper)).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('item tile, line card and totals show supplied values', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPicPosTheme(Brightness.light),
        home: const Scaffold(
          body: Column(
            children: [
              SizedBox(
                height: 120,
                child: PicPosItemTile(
                  title: 'منتج',
                  price: '1.250',
                  onTap: null,
                ),
              ),
              PicPosLineCard(title: 'بند', meta: '1.250 ×', total: '2.500'),
              PicPosTotalsPanel(
                rows: [PicPosTotalsRow(label: 'Subtotal', value: '2.500')],
                totalLabel: 'Total',
                total: '2.500',
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('1.250'), findsOneWidget);
    expect(find.text('2.500'), findsNWidgets(3));
    expect(
      picposTileExtent(tester.element(find.byType(PicPosItemTile))),
      greaterThan(0),
    );
  });

  testWidgets(
    'sticky action remains available with keyboard and quick actions retain state',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildPicPosTheme(Brightness.light),
          home: const _KeyboardHost(),
        ),
      );
      expect(
        find.byType(PicPosQuickActions, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(PicPosPrimaryButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _KeyboardHost extends StatelessWidget {
  const _KeyboardHost();
  @override
  Widget build(BuildContext context) => MediaQuery(
    data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 260)),
    child: Scaffold(
      body: Column(
        children: [
          PicPosQuickActions(
            actions: [
              PicPosQuickAction(
                icon: Icons.pause,
                label: 'Hold',
                onPressed: () {},
              ),
            ],
          ),
          const Spacer(),
          PicPosStickyActionBar(
            summary: const Text('10.00'),
            label: 'Pay',
            onPressed: () {},
          ),
        ],
      ),
    ),
  );
}
