import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

const _noItems = 'No items are available for this branch yet.';

void main() {
  setUpAll(loadTestFonts);

  Future<FakeDesktop> open(
    WidgetTester tester,
    FakeDesktop desktop, {
    bool settle = true,
  }) async {
    setSurface(tester, kPhone);
    await pumpSale(tester, () => SalePage(apiOverride: desktop.api()));
    if (settle) {
      // Deterministic: let the first load finish without advancing the clock
      // anywhere near the 2 s retry timer.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
    return desktop;
  }

  testWidgets('a failed first load shows the error state, then reloads the catalog '
      'by itself (no tap)', (tester) async {
    final desktop = FakeDesktop()
      ..bootstrapFailures.add(ApiError.network(TimeoutException('slow')));
    await open(tester, desktop);

    expect(find.byKey(const Key('sale.error')), findsOneWidget);
    expect(find.text('timed out'), findsOneWidget);
    expect(find.text('Could not connect — retry'), findsOneWidget);
    expect(find.text(_noItems), findsNothing, reason: 'an error is not an empty branch');
    expect(find.text('Tea'), findsNothing);

    await tester.pump(const Duration(seconds: 2)); // first backoff step
    await tester.pumpAndSettle();

    expect(find.text('Tea'), findsOneWidget);
    expect(find.byKey(const Key('sale.error')), findsNothing);
    expect(find.text('Online'), findsOneWidget);
  });

  testWidgets('the retry backoff grows 2 s, 4 s, 8 s and keeps reloading', (tester) async {
    final desktop = FakeDesktop()
      ..bootstrapFailures.addAll([
        for (var i = 0; i < 4; i++) ApiError.network(Exception('connection refused')),
      ]);
    await open(tester, desktop);
    expect(desktop.bootstrapCalls, 1);

    await tester.pump(const Duration(milliseconds: 1500));
    expect(desktop.bootstrapCalls, 1, reason: 'not before 2 s');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(desktop.bootstrapCalls, 2);

    await tester.pump(const Duration(seconds: 3));
    expect(desktop.bootstrapCalls, 2, reason: 'second wait is 4 s');
    await tester.pump(const Duration(seconds: 1, milliseconds: 100));
    await tester.pumpAndSettle();
    expect(desktop.bootstrapCalls, 3);
    expect(find.text('Tea'), findsNothing);
    expect(find.byKey(const Key('sale.error')), findsOneWidget);

    await tester.pump(const Duration(seconds: 8, milliseconds: 100));
    await tester.pumpAndSettle();
    expect(desktop.bootstrapCalls, 4);
    await tester.pump(const Duration(seconds: 15, milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('Tea'), findsOneWidget, reason: '4 failures then success');
  });

  testWidgets('a non-API exception is an error state, never a silent empty screen', (
    tester,
  ) async {
    final desktop = FakeDesktop()..bootstrapFailures.add(const FormatException('bad json'));
    await open(tester, desktop);

    expect(find.byKey(const Key('sale.error')), findsOneWidget);
    expect(find.text('unexpected reply from the desktop'), findsOneWidget);
    expect(find.text(_noItems), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Tea'), findsOneWidget);
  });

  testWidgets('a slow load shows «connecting», not «no items»', (tester) async {
    final gate = Completer<void>();
    final desktop = FakeDesktop()..bootstrapGate = gate;
    await open(tester, desktop, settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('sale.loading')), findsOneWidget);
    expect(find.text('Connecting to the office desktop…'), findsOneWidget);
    expect(find.text('Connecting'), findsOneWidget, reason: 'neutral pill, not «Offline»');
    expect(find.text('Offline'), findsNothing);
    expect(find.text(_noItems), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Tea'), findsOneWidget);
    expect(find.byKey(const Key('sale.loading')), findsNothing);
  });

  testWidgets('a truly empty branch still says so', (tester) async {
    final desktop = FakeDesktop()..catalog = [];
    await open(tester, desktop);
    expect(find.text(_noItems), findsOneWidget);
    expect(find.byKey(const Key('sale.error')), findsNothing);
  });

  testWidgets('resuming the app reloads a missing catalog immediately', (tester) async {
    final desktop = FakeDesktop()
      ..bootstrapFailures.add(ApiError.network(Exception('connection refused')));
    await open(tester, desktop);
    expect(find.byKey(const Key('sale.error')), findsOneWidget);
    final calls = desktop.bootstrapCalls;

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    expect(desktop.bootstrapCalls, greaterThan(calls));
    expect(find.text('Tea'), findsOneWidget, reason: 'no waiting for the backoff timer');
  });

  testWidgets('the retry button reloads right now', (tester) async {
    final desktop = FakeDesktop()
      ..bootstrapFailures.add(ApiError.network(Exception('refused')));
    await open(tester, desktop);
    expect(find.byKey(const Key('sale.error')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sale.retry')));
    await tester.pumpAndSettle();
    expect(find.text('Tea'), findsOneWidget);
  });

  testWidgets('pull to refresh reloads the whole catalog', (tester) async {
    final desktop = FakeDesktop();
    await open(tester, desktop);
    final before = desktop.bootstrapCalls;
    desktop.catalog = [...desktop.catalog, FakeDesktop.product(14, 'Honey', '444', 9)];

    await tester.fling(find.text('Tea'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(desktop.bootstrapCalls, greaterThan(before));
    expect(find.text('Honey'), findsOneWidget);
  });

  testWidgets('one failed probe is a blip; the status line explains an outage', (
    tester,
  ) async {
    final desktop = FakeDesktop();
    await open(tester, desktop);
    expect(find.textContaining('Last successful contact'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);

    desktop.bootstrapFailures.addAll([
      ApiError.network(TimeoutException('slow')),
      ApiError.network(TimeoutException('slow')),
    ]);
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(find.text('Online'), findsOneWidget, reason: 'a single failure is tolerated');
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    expect(find.text('Offline'), findsOneWidget);
    expect(
      find.textContaining('the desktop is unreachable (timed out)'),
      findsOneWidget,
    );
    expect(find.text('Tea'), findsOneWidget, reason: 'the catalog stays on screen');
  });

  testWidgets('a 403 «server not accepting requests» is offline-and-retry, not a '
      'logout', (tester) async {
    final desktop = FakeDesktop()
      ..bootstrapFailures.add(rejection(403, ApiError.serverNotAcceptingCode));
    await open(tester, desktop);
    expect(find.text('the desktop is restarting its service'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Tea'), findsOneWidget);
  });
}
