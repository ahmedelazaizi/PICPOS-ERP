import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'reports_fixture.dart';
import 'support.dart';

const _reportsTab = 2;
const _title = 'مبيعات آخر 30 يوماً';

DateTime _day(int back) {
  final n = DateTime.now().toUtc();
  return DateTime.utc(n.year, n.month, n.day - back, 6);
}

String _key(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Signed `kpi.today` rows of [sales] (days back -> figure) for [scope];
/// [tamper] days carry a figure changed after signing.
Future<List<Map<String, Object?>>> _rows(
  PayloadSigner signer,
  Map<int, String> sales, {
  String scope = 'all',
  Set<int> tamper = const {},
}) async {
  final out = <Map<String, Object?>>[];
  for (final e in sales.entries) {
    final row = await buildSignedSnapshot(
      signer,
      kind: SnapshotKinds.kpiToday,
      scope: scope,
      asOf: _day(e.key),
      data: {'netSales': e.value, 'invoiceCount': 1},
    );
    if (tamper.contains(e.key)) (row['payload']! as Map)['netSales'] = '999,999.000';
    out.add(row);
  }
  return out;
}

class _Phone {
  _Phone(this.session, this.transport);
  final AdminSession session;
  final FakeTransport transport;
}

Future<_Phone> _phone(
  List<SignedPayload> reportItems,
  FakeHandler handler,
) async {
  final signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 3 + i));
  final transport = FakeTransport(TransportKind.cloud, handler: handler);
  final session = sessionWith(reportItems)
    ..verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64())
    ..client = CloudManageClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'widget-test'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );
  trendSigner = signer;
  return _Phone(session, transport);
}

late PayloadSigner trendSigner;

ApiResponse _items(List<Map<String, Object?>> rows) =>
    ApiResponse(200, jsonEncode({'items': rows, 'serverTime': DateTime.now().millisecondsSinceEpoch}));

Future<void> _open(WidgetTester tester, AdminSession s, {String locale = 'ar', double scale = 1.0, Size size = kPhone}) async {
  setSurface(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    PicPosAdminApp(
      settings: PicPosAppSettings(locale: Locale(locale)),
      session: s,
      startInShell: true,
      initialDestination: _reportsTab,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder f) =>
    tester.scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).first);

void main() {
  setUpAll(loadTestFonts);

  testWidgets('draws one bar per day with a snapshot, values as text, gaps left empty', (tester) async {
    late List<Map<String, Object?>> rows;
    final p = await _phone(allBranchesItems(), (r) => _items(rows));
    rows = (await tester.runAsync(() => _rows(trendSigner, {0: '3,000.000', 2: '1,500.500', 5: '900.000'})))!;
    await _open(tester, p.session);
    await _scrollTo(tester, find.text(_title));
    final q = p.transport.requests.singleWhere((r) => r.query['history'] == '1');
    expect(q.query['kinds'], 'kpi.today');
    expect(q.query['branch'], 'all');
    expect(find.byKey(const Key('trend.chart')), findsOneWidget);
    for (final back in [0, 2, 5]) {
      expect(find.byKey(Key('trend.bar.${_key(_day(back))}')), findsOneWidget, reason: 'day -$back');
      expect(find.byKey(Key('trend.value.${_key(_day(back))}')), findsOneWidget);
    }
    expect(find.byWidgetPredicate((w) => w.key.toString().contains('trend.bar.')), findsNWidgets(3));
    // Missing days are left empty: nothing is invented, least of all zero.
    for (final back in [1, 3, 4]) {
      expect(find.byKey(Key('trend.bar.${_key(_day(back))}')), findsNothing);
      expect(find.byKey(Key('trend.value.${_key(_day(back))}')), findsNothing);
    }
    expect(find.widgetWithText(AmountText, '1,500.500'), findsOneWidget);
    expect(find.widgetWithText(AmountText, '0.000'), findsNothing);
    expect(find.text('صافي المبيعات قبل الضريبة · يومياً · كل الفروع'), findsOneWidget);
  });

  testWidgets('a row without a valid signature is never drawn', (tester) async {
    late List<Map<String, Object?>> rows;
    final p = await _phone(allBranchesItems(), (r) => _items(rows));
    rows = (await tester.runAsync(
      () => _rows(trendSigner, {0: '3,000.000', 1: '2,000.000', 2: '1,000.000'}, tamper: {1}),
    ))!;
    await _open(tester, p.session);
    await _scrollTo(tester, find.text(_title));
    expect(find.byKey(Key('trend.bar.${_key(_day(1))}')), findsNothing);
    expect(find.byKey(Key('trend.value.${_key(_day(1))}')), findsNothing);
    expect(find.text('999,999.000'), findsNothing);
    expect(find.byKey(Key('trend.bar.${_key(_day(0))}')), findsOneWidget);
    expect(find.byKey(Key('trend.bar.${_key(_day(2))}')), findsOneWidget);
    expect(find.text('1 يوماً لم يُتحقق من توقيعه ولم يُعرض'), findsOneWidget);
  });

  testWidgets('an all-branches request that the cloud answers empty reads «لا بيانات لهذا النطاق»', (tester) async {
    final p = await _phone(allBranchesItems(), (r) => _items(const []));
    await _open(tester, p.session);
    await _scrollTo(tester, find.byKey(const Key('trend.noData')));
    expect(find.text('لا بيانات لهذا النطاق'), findsOneWidget);
    expect(find.byKey(const Key('trend.chart')), findsNothing);
  });

  testWidgets('a branch-limited user is asked for branch:N, never all', (tester) async {
    late List<Map<String, Object?>> rows;
    final p = await _phone(branchItems(2), (r) => _items(rows));
    rows = (await tester.runAsync(
      () => _rows(trendSigner, {0: '700.000', 3: '800.000'}, scope: 'branch:2'),
    ))!;
    await _open(tester, p.session, size: const Size(411, 4000));
    final q = p.transport.requests.where((r) => r.query['history'] == '1').toList();
    expect(q, hasLength(1));
    expect(q.single.query['branch'], '2');
    expect(find.byKey(Key('trend.bar.${_key(_day(3))}')), findsOneWidget);
    expect(find.text('صافي المبيعات قبل الضريبة · يومياً · فرع 2'), findsOneWidget);
  });

  testWidgets('an old cloud (only the latest row, or an error) keeps the section hidden', (tester) async {
    late List<Map<String, Object?>> rows;
    final p = await _phone(allBranchesItems(), (r) => _items(rows));
    rows = (await tester.runAsync(() => _rows(trendSigner, {0: '3,000.000'})))!;
    await _open(tester, p.session, size: const Size(411, 4000));
    expect(find.text(_title), findsNothing);
    final failing = await _phone(allBranchesItems(), (_) => const ApiResponse(404, '{}'));
    await tester.pumpWidget(const SizedBox());
    await _open(tester, failing.session, size: const Size(411, 4000));
    expect(find.text(_title), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a session with no client shows no chart and the page still works', (tester) async {
    await _open(tester, sessionWith(allBranchesItems()), size: const Size(411, 4000));
    expect(find.text(_title), findsNothing);
    expect(find.text('الشهر حتى اليوم'), findsOneWidget);
  });

  group('RTL / LTR and font scale', () {
    for (final locale in ['ar', 'en']) {
      for (final scale in [.85, 1.3]) {
        testWidgets('$locale ×$scale', (tester) async {
          late List<Map<String, Object?>> rows;
          final p = await _phone(allBranchesItems(), (r) => _items(rows));
          rows = (await tester.runAsync(
            () => _rows(trendSigner, {for (var i = 0; i < 30; i += 2) i: '${i + 1},000.000'}),
          ))!;
          await _open(tester, p.session, locale: locale, scale: scale, size: const Size(360, 640));
          for (var i = 0; i < 40; i++) {
            await tester.drag(find.byType(ListView).first, const Offset(0, -500));
            await tester.pump();
            expect(tester.takeException(), isNull, reason: 'scroll $i');
          }
          expect(find.byKey(const Key('trend.chart')), findsOneWidget);
        });
      }
    }
  });
}
