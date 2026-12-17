import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/reports/trend_data.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'reports_fixture.dart';
import 'support.dart';

/// CON-AA: the phone reads «مجمل الربح» from `profit.*` (guarded by
/// `dashboard_profit`), shows «—» without it, and never shows a `grossProfit`
/// that an older office still put in `kpi.*` (security first). The trend chart
/// keys days by the office-local day signed in the payload.
const _gross = 'مجمل الربح';
const _stale = '999,999.000';

Future<void> _open(WidgetTester tester, List<SignedPayload> items, int tab) async {
  setSurface(tester, const Size(411, 4000));
  await tester.pumpWidget(
    PicPosAdminApp(
      settings: PicPosAppSettings(locale: const Locale('ar')),
      session: sessionWith(items),
      startInShell: true,
      initialDestination: tab,
    ),
  );
  await tester.pumpAndSettle();
}

SignedPayload _kpiToday({Map<String, Object?> extra = const {}}) => snap(
  SnapshotKinds.kpiToday,
  'all',
  {'netSales': '3,210.500', 'invoiceCount': 9, 'returns': '2.500', ...extra},
);

void main() {
  setUpAll(loadTestFonts);

  group('dashboard card', () {
    testWidgets('reads the figure from profit.today', (tester) async {
      await _open(tester, [
        _kpiToday(),
        snap(SnapshotKinds.profitToday, 'all', {'netProfit': '1.000', 'grossProfit': '1,000.750'}),
      ], 0);
      expect(find.text(_gross), findsOneWidget);
      expect(find.text('1,000.750'), findsOneWidget);
      expect(find.text('—'), findsNothing);
    });

    testWidgets('no profit snapshot (user without dashboard_profit): «—»', (tester) async {
      await _open(tester, [_kpiToday()], 0);
      expect(find.text(_gross), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stale grossProfit in kpi.today (older office) is never shown', (tester) async {
      await _open(tester, [_kpiToday(extra: {'grossProfit': _stale})], 0);
      expect(find.text(_stale), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('profit.today without grossProfit (older office): «—»', (tester) async {
      await _open(tester, [
        _kpiToday(extra: {'grossProfit': _stale}),
        snap(SnapshotKinds.profitToday, 'all', {'netProfit': '1.000'}),
      ], 0);
      expect(find.text(_stale), findsNothing);
      expect(find.text('—'), findsOneWidget);
    });
  });

  group('reports month section', () {
    testWidgets('gross profit comes from profit.month / profit.today', (tester) async {
      await _open(tester, allBranchesItems(), 2);
      expect(find.text(_gross), findsWidgets);
      expect(find.widgetWithText(AmountText, '40,100.125'), findsOneWidget);
      expect(find.widgetWithText(AmountText, '1,000.750'), findsOneWidget);
    });

    testWidgets('without profit snapshots the line is not drawn, a stale kpi value is not shown', (tester) async {
      await _open(tester, [
        snap(SnapshotKinds.kpiMonth, 'all', {
          'netSales': '9.000',
          'invoiceCount': 1,
          'returns': '0.000',
          'grossProfit': _stale,
        }),
        snap(SnapshotKinds.kpiToday, 'all', {'netSales': '1.000', 'grossProfit': _stale}),
      ], 2);
      expect(find.widgetWithText(AmountText, '9.000'), findsOneWidget);
      expect(find.text(_gross), findsNothing);
      expect(find.text(_stale), findsNothing);
      expect(find.widgetWithText(AmountText, _stale), findsNothing);
    });
  });

  group('trend days (defect 374)', () {
    late PayloadSigner signer;
    late PayloadVerifier verifier;
    setUp(() async {
      signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 21 + i));
      verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64());
    });

    Future<Map<String, Object?>> row(DateTime asOf, String sales, {String? day}) =>
        buildSignedSnapshot(
          signer,
          kind: SnapshotKinds.kpiToday,
          scope: 'all',
          asOf: asOf,
          data: {'netSales': sales, 'invoiceCount': 1, 'day': ?day},
        );

    CloudManageClient clientOf(List<Map<String, Object?>> rows) => CloudManageClient(
      transport: FakeTransport(
        TransportKind.cloud,
        handler: (_) => ApiResponse(200, jsonEncode({'items': rows})),
      ),
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );

    test('a sale after local midnight lands on the local day, not the UTC day before', () async {
      // 12:00 on the 16th and 01:22 on the 17th, office time (UTC+2).
      final rows = [
        await row(DateTime.utc(2026, 12, 16, 10), '20.000', day: '2026-12-16'),
        await row(DateTime.utc(2026, 12, 16, 23, 22), '30.000', day: '2026-12-17'),
      ];
      final trend = await loadSalesTrend(
        client: clientOf(rows),
        verifier: verifier,
        scope: 'all',
        now: DateTime.utc(2026, 12, 16, 23, 30),
      );
      final byDay = {for (final p in trend!.days.whereType<TrendPoint>()) p.day: p.text};
      expect(byDay, {'2026-12-16': '20.000', '2026-12-17': '30.000'});
      expect(trend.days.length, kTrendDays);
      expect(trend.days.last?.day, '2026-12-17', reason: 'the window ends at the office day');
    });

    test('an older office (no day) keeps the UTC derivation', () async {
      final rows = [
        await row(DateTime.utc(2026, 12, 15, 10), '1.000'),
        await row(DateTime.utc(2026, 12, 16, 10), '2.000'),
      ];
      final trend = await loadSalesTrend(
        client: clientOf(rows),
        verifier: verifier,
        scope: 'all',
        now: DateTime.utc(2026, 12, 16, 12),
      );
      expect({for (final p in trend!.days.whereType<TrendPoint>()) p.day: p.text}, {
        '2026-12-15': '1.000',
        '2026-12-16': '2.000',
      });
    });

    test('an unusable day is ignored; a forged day fails verification and is dropped', () async {
      final far = await row(DateTime.utc(2026, 12, 16, 10), '5.000', day: '2026-12-30');
      final forged = await row(DateTime.utc(2026, 12, 15, 10), '7.000', day: '2026-12-15');
      (forged['payload']! as Map)['day'] = '2026-12-14';
      final trend = await loadSalesTrend(
        client: clientOf([far, forged]),
        verifier: verifier,
        scope: 'all',
        now: DateTime.utc(2026, 12, 16, 12),
      );
      expect({for (final p in trend!.days.whereType<TrendPoint>()) p.day: p.text}, {'2026-12-16': '5.000'});
      expect(trend.unverified, 1);
    });
  });
}
