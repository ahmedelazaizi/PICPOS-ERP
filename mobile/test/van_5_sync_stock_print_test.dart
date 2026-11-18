import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_van/data/local_store.dart';
import 'package:picpos_van/domain/sale_math.dart' show CartLine;
import 'package:picpos_van/l10n/strings.dart';
import 'package:picpos_van/printing/print_service.dart';
import 'package:picpos_van/printing/printer_transport.dart';
import 'package:picpos_van/screens/common.dart';
import 'package:picpos_van/screens/print_screen.dart';
import 'package:picpos_van/screens/sync_screen.dart';

import 'support/fakes.dart';

class _Printer implements PrinterTransport {
  @override
  Future<List<PrinterDevice>> pairedDevices() async => const [PrinterDevice('MPT-II', '00:11:22:33:44:55')];
  @override
  Future<void> send(String address, List<int> bytes) async {}
}

typedef _Scenario = ({String locale, double scale, double keyboard});

const _scenarios = <_Scenario>[
  (locale: 'ar', scale: 1.0, keyboard: 0),
  (locale: 'ar', scale: 1.3, keyboard: 0),
  (locale: 'ar', scale: 1.3, keyboard: 330),
  (locale: 'en', scale: 1.3, keyboard: 0),
  (locale: 'en', scale: 1.3, keyboard: 330),
];

Future<void> _pump(WidgetTester tester, _Scenario sc, Widget home, {PrintService? printing, required dynamic controller}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.viewInsets = FakeViewPadding(bottom: sc.keyboard);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);
  Widget app = AppScope(
    controller: controller,
    child: MaterialApp(
      locale: Locale(sc.locale),
      supportedLocales: S.supported,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildPicPosTheme(Brightness.light),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(sc.scale),
            viewInsets: EdgeInsets.only(bottom: sc.keyboard),
          ),
          child: home,
        ),
      ),
    ),
  );
  if (printing != null) app = PrintScope(service: printing, child: app);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void _expectTarget(WidgetTester tester, Finder f, {double min = 48, String? why}) {
  expect(f, findsOneWidget, reason: why);
  final size = tester.getSize(f);
  expect(size.height, greaterThanOrEqualTo(min), reason: '$why height');
  expect(size.width, greaterThanOrEqualTo(48), reason: '$why width');
}

Future<void> _reveal(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(f);
}

void _expectFontsReadable(WidgetTester tester) {
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    final size = rt.text.style?.fontSize;
    if (size != null) expect(size, greaterThanOrEqualTo(12), reason: rt.text.toPlainText());
  }
}

Future<void> _seedOutbox(dynamic c) async {
  await c.store.addOutbox(OutboxEntry(
    globalId: 'pend', kind: 'visit', createdAt: DateTime(2026, 5, 1),
    payload: {'globalId': 'pend', 'kind': 'visit', 'customerGlobalId': 'c2'},
  ));
  final rejected = OutboxEntry(
    globalId: 'rej', kind: 'visit', createdAt: DateTime(2026, 5, 1),
    payload: {'globalId': 'rej', 'kind': 'visit', 'customerGlobalId': 'c1'},
    status: OutboxStatus.rejected,
    error: 'customer_not_on_route',
  );
  await c.store.addOutbox(rejected);
}

void main() {
  for (final sc in _scenarios) {
    final tag = '${sc.locale}, ${sc.scale}, IME ${sc.keyboard}';

    testWidgets('VAN-5 sync tab: $tag', (tester) async {
      final (c, _) = await readyController();
      await _seedOutbox(c);
      await _pump(tester, sc, const Scaffold(body: SafeArea(child: SyncScreen())), controller: c);
      expect(tester.takeException(), isNull);
      final sync = find.byKey(const Key('syncNow'));
      await tester.ensureVisible(sync);
      _expectTarget(tester, sync, min: 56, why: 'syncNow');
      expect(
        tester.widget<FilledButton>(find.descendant(of: sync, matching: find.byType(FilledButton))).style?.backgroundColor?.resolve({}),
        PicPosTokens.successStrong,
      );
      expect(find.byType(PicPosLineCard, skipOffstage: false), findsNWidgets(2), reason: 'one card per outbox row needing attention');
      _expectFontsReadable(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VAN-5 van stock: $tag', (tester) async {
      final (c, _) = await readyController();
      await _pump(tester, sc, const Scaffold(body: SafeArea(child: VanStockScreen())), controller: c);
      expect(tester.takeException(), isNull);
      expect(find.byType(PicPosLineCard), findsNWidgets(2));
      // Quantity sits at the end side of the row: left in RTL, right in LTR.
      final qty = tester.getCenter(find.text('20')).dx;
      final name = tester.getCenter(find.text('خبز')).dx;
      expect(qty < name, sc.locale == 'ar');
      _expectFontsReadable(tester);
    });

    testWidgets('VAN-5 print center: $tag', (tester) async {
      final (c, _) = await readyController();
      final ps = PrintService(controller: c, transport: _Printer());
      await ps.init();
      await ps.saveSettings(const PrinterSettings(address: '00:11:22:33:44:55', name: 'MPT-II'));
      final sale = await c.createSale(
        customerGlobalId: 'c2',
        lines: [CartLine(productGlobalId: 'p1', name: 'water', unitPrice: 2.5, taxRate: 16, quantity: 1)],
        paid: 2.9,
      );
      ps.queue = [PrintJob(globalId: 'q1', kind: 'sale', number: 'VS-1', queuedAt: DateTime(2026, 5, 1), lastError: 'connectFailed')];
      await _pump(tester, sc, const PrintCenterScreen(), printing: ps, controller: c);
      expect(tester.takeException(), isNull);

      final back = find.byKey(const Key('printBack'));
      _expectTarget(tester, back, why: 'back');
      final mid = tester.view.physicalSize.width / 2;
      // Same as the shell: the hero bar's actions sit at the end side.
      expect(tester.getCenter(back).dx > mid, sc.locale == 'en', reason: 'back is the last hero action');

      for (final key in ['choosePrinter', 'testPrint', 'printOnSave', 'retryPrints', 'reprint-${sale.globalId}']) {
        final f = find.byKey(Key(key));
        await _reveal(tester, f);
        _expectTarget(tester, f, why: key);
      }
      final discard = find.byTooltip(S.of(tester.element(find.byType(PrintCenterScreen))).t('discard'));
      await _reveal(tester, discard);
      _expectTarget(tester, discard, why: 'discard');
      expect(find.byType(PicPosLineCard, skipOffstage: false), findsNWidgets(2), reason: 'queue job + history entry');
      _expectFontsReadable(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VAN-5 printer picker: $tag', (tester) async {
      final (c, _) = await readyController();
      final ps = PrintService(controller: c, transport: _Printer());
      await ps.init();
      await _pump(tester, sc, const PrinterPickerScreen(), printing: ps, controller: c);
      expect(tester.takeException(), isNull);
      _expectTarget(tester, find.byKey(const Key('printBack')), why: 'back');
      _expectTarget(tester, find.byKey(const Key('printerRefresh')), why: 'refresh');
      _expectTarget(tester, find.byKey(const Key('printer-00:11:22:33:44:55')), why: 'printer row');
      _expectFontsReadable(tester);
    });
  }
}
