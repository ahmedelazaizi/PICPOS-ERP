// Predictive item search: the lookup page and the shared ScanField picker.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/app.dart';
import 'package:picpos_warehouse/l10n/strings.dart';
import 'package:picpos_warehouse/printing/label_printer.dart';
import 'package:picpos_warehouse/session/wh_session.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_ops.dart';
import 'package:picpos_warehouse/widgets/wh_widgets.dart';

import 'fakes.dart';
import 'support.dart';

const _items = [
  {'id': 1, 'code': 'P-1', 'barcode': '6221234567890', 'name': 'Milk 1L', 'wh': '12.0'},
  {'id': 2, 'code': 'P-2', 'barcode': '6220000000002', 'name': 'Milk Powder', 'wh': '3.0'},
  {'id': 3, 'code': 'P-3', 'barcode': '6220000000003', 'name': 'حليب كامل الدسم', 'wh': '8.0'},
  {'id': 4, 'code': 'P-4', 'barcode': null, 'name': 'Cheese', 'wh': '1.0'},
];

/// An office whose items route filters by `q` like the real search does.
class _SearchDesktop extends FakeDesktop {
  final queries = <String>[];
  @override
  ApiResponse handle(ApiRequest r) {
    if (r.path == '/api/m1/wh/items' && r.query['q'] != null) {
      final q = r.query['q']!.toLowerCase();
      queries.add(q);
      final rows = [
        for (final i in _items)
          if ('${i['name']}'.toLowerCase().contains(q)) i,
      ];
      return ApiResponse(
        200,
        jsonEncode({
          'items': [
            for (final i in rows)
              {
                'id': i['id'],
                'code': i['code'],
                'barcode': i['barcode'],
                'name': i['name'],
                'stock': [
                  {'warehouseId': 1, 'warehouse': 'Main store', 'quantity': i['wh'], 'reserved': '0'},
                ],
              },
          ],
          'warehouses': <Object>[],
        }),
      );
    }
    return super.handle(r);
  }
}

Future<WhSession> _signedIn(FakeDesktop d) async {
  final s = d.session(MemorySecretStore());
  await s.restore();
  await s.pair(PairingPayload.parse(d.qr()));
  await s.login('ali', 'pw');
  return s;
}

final _field = find.byKey(const Key('lookup.field'));
final _panel = find.byKey(const Key('wh.suggestions'));
Finder _sug(int id) => find.byKey(ValueKey('wh.suggestion-$id'));
const _debounce = Duration(milliseconds: 300);

Future<_SearchDesktop> _openLookup(WidgetTester tester, {Locale locale = const Locale('en')}) async {
  setSurface(tester, kPhone);
  final desktop = _SearchDesktop();
  await tester.pumpWidget(PicPosWarehouseApp(
    key: UniqueKey(),
    settings: PicPosAppSettings(locale: locale),
    session: await _signedIn(desktop),
    store: WhLocalStore.memory(),
    initialDestination: 1,
    lockEnabled: false,
  ));
  await tester.pumpAndSettle();
  return desktop;
}

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.enterText(field, text);
  await tester.pump(_debounce);
  await tester.pump();
}

void main() {
  setUpAll(loadTestFonts);

  group('lookup page', () {
    testWidgets('typing a name shows debounced suggestions with name, code, barcode and stock', (tester) async {
      final d = await _openLookup(tester);
      await tester.enterText(_field, 'milk');
      await tester.pump(const Duration(milliseconds: 100));
      expect(d.queries, isEmpty, reason: 'still inside the debounce');
      await tester.pump(_debounce);
      await tester.pumpAndSettle();

      expect(d.queries, ['milk']);
      expect(_panel, findsOneWidget);
      expect(_sug(1), findsOneWidget);
      expect(_sug(2), findsOneWidget);
      expect(find.descendant(of: _sug(1), matching: find.text('Milk 1L')), findsOneWidget);
      expect(find.descendant(of: _sug(1), matching: find.textContaining('6221234567890')), findsOneWidget);
      expect(find.descendant(of: _sug(1), matching: find.textContaining('12.0')), findsOneWidget);
    });

    testWidgets('fewer than 2 characters never calls the office', (tester) async {
      final d = await _openLookup(tester);
      await _type(tester, _field, 'm');
      expect(d.queries, isEmpty);
      expect(_panel, findsNothing);
    });

    testWidgets('quick typing sends only the last query (stale ones are dropped)', (tester) async {
      final d = await _openLookup(tester);
      await tester.enterText(_field, 'mi');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(_field, 'mil');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(_field, 'milk p');
      await tester.pump(_debounce);
      await tester.pumpAndSettle();
      expect(d.queries, ['milk p']);
      expect(_sug(2), findsOneWidget);
      expect(_sug(1), findsNothing);
    });

    testWidgets('tapping a suggestion shows that item and hides the dropdown', (tester) async {
      final d = await _openLookup(tester);
      await _type(tester, _field, 'milk');
      await tester.tap(_sug(2));
      await tester.pumpAndSettle();
      expect(_panel, findsNothing);
      expect(find.text('Milk Powder'), findsOneWidget);
      expect(find.text('3.0'), findsOneWidget);
      expect(d.queries, ['milk'], reason: 'the picked item already carries its stock: no extra request');
    });

    testWidgets('Enter picks the highlighted suggestion; arrows move the highlight', (tester) async {
      await _openLookup(tester);
      await tester.tap(_field);
      await _type(tester, _field, 'milk');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Milk Powder'), findsOneWidget);
      expect(find.text('Milk 1L'), findsNothing);
    });

    testWidgets('a barcode goes straight to the exact lookup, no name search', (tester) async {
      final d = await _openLookup(tester);
      await tester.enterText(_field, '6221234567890');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(d.queries, isEmpty);
      expect(_panel, findsNothing);
      expect(find.text('Milk 1L'), findsOneWidget);
    });

    testWidgets('no match shows the no-results row (Arabic text works too)', (tester) async {
      final d = await _openLookup(tester);
      await _type(tester, _field, 'zzzz');
      expect(find.byKey(const Key('wh.noResults')), findsOneWidget);
      expect(find.text('No results'), findsOneWidget);
      await _type(tester, _field, 'حليب');
      expect(_sug(3), findsOneWidget);
      expect(d.queries, contains('حليب'));
    });

    testWidgets('Arabic locale shows the Arabic no-results row', (tester) async {
      await _openLookup(tester, locale: const Locale('ar'));
      await _type(tester, _field, 'zzzz');
      expect(find.text('لا توجد نتائج'), findsOneWidget);
    });

    testWidgets('office unreachable: earlier answers are filtered locally and labelled', (tester) async {
      final d = await _openLookup(tester);
      await _type(tester, _field, 'milk');
      expect(_sug(1), findsOneWidget);

      d.transports.last.failWith = ApiError.network('offline');
      await _type(tester, _field, 'milk pow');
      expect(find.byKey(const Key('wh.cachedResults')), findsOneWidget);
      expect(_sug(2), findsOneWidget, reason: 'seen in the earlier answer');
      expect(_sug(1), findsNothing, reason: 'does not match "milk pow"');
      await tester.tap(_sug(2));
      await tester.pumpAndSettle();
      expect(find.text(S.table.lookup('searchSavedResults', ar: false)), findsOneWidget);
      expect(find.text('3.0'), findsNothing, reason: 'cached stock must not look live after selecting a hit');
    });
  });

  group('ScanField item picker', () {
    Future<(List<String>, List<WhItem>, _SearchDesktop)> pump(WidgetTester tester, {bool withPick = false, bool predictive = true}) async {
      setSurface(tester, kPhone);
      final d = _SearchDesktop();
      final ops = WhOps(session: await _signedIn(d), store: WhLocalStore.memory(), printer: const NoPrinter());
      final scans = <String>[];
      final picks = <WhItem>[];
      await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'Test',
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(8),
            child: ScanField(ops: ops, onScan: scans.add, predictive: predictive, onPickItem: withPick ? picks.add : null),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return (scans, picks, d);
    }

    final field = find.byKey(const Key('scan.field'));

    testWidgets('a picked suggestion reaches onScan with its barcode (backward compatible)', (tester) async {
      final (scans, _, _) = await pump(tester);
      await _type(tester, field, 'milk');
      await tester.tap(_sug(1));
      await tester.pumpAndSettle();
      expect(scans, ['6221234567890']);
      expect(_panel, findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    });

    testWidgets('an item without a barcode falls back to its code', (tester) async {
      final (scans, _, _) = await pump(tester);
      await _type(tester, field, 'cheese');
      await tester.tap(_sug(4));
      await tester.pumpAndSettle();
      expect(scans, ['P-4']);
    });

    testWidgets('onPickItem receives the whole item instead of onScan', (tester) async {
      final (scans, picks, _) = await pump(tester, withPick: true);
      await _type(tester, field, 'milk');
      await tester.tap(_sug(2));
      await tester.pumpAndSettle();
      expect(scans, isEmpty);
      expect(picks.single.id, 2);
      expect(picks.single.name, 'Milk Powder');
    });

    testWidgets('a scanned barcode + Enter goes to onScan without any name search', (tester) async {
      final (scans, _, d) = await pump(tester);
      await tester.enterText(field, '6221234567890');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(scans, ['6221234567890']);
      expect(d.queries, isEmpty);
    });

    testWidgets('Enter on a typed name picks the top suggestion even before the debounce', (tester) async {
      final (scans, _, _) = await pump(tester);
      await tester.enterText(field, 'milk');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(scans, ['6221234567890']);
    });

    testWidgets('predictive: false is a plain scan field (no search, no dropdown)', (tester) async {
      final (scans, _, d) = await pump(tester, predictive: false);
      await _type(tester, field, 'milk');
      expect(d.queries, isEmpty);
      expect(_panel, findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(scans, ['milk']);
    });
  });

  test('search strings exist in Arabic and English', () {
    expect(S.table.coverageProblems(), isEmpty);
    expect(S.table.entries['searchNoResults'], ('لا توجد نتائج', 'No results'));
  });
}
