// CON-V (defect 375): the returns button and tab are shown only to a user who
// holds `pos_return` or `sales_return_create` (fully or conditionally); with no
// permission list in the bootstrap the old behaviour (shown) stays.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/screens/holds_page.dart';
import 'package:picpos_pos/screens/returns_page.dart';
import 'package:picpos_pos/screens/settings_page.dart';
import 'package:picpos_pos/screens/shift_page.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/shell/pos_return_access.dart';
import 'package:picpos_pos/shell/pos_shell.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

const _returnsButton = Key('sale.returns');

/// The fake desktop plus an empty returns list (the returns tab loads it).
class _Office extends FakeDesktop {
  @override
  Future<ApiResponse> send(ApiRequest request) => request.path == '/api/m1/pos/returns/invoices'
      ? Future.value(const ApiResponse(200, '{"sales":[]}'))
      : super.send(request);
}

Future<PosSession> _session(FakeDesktop desktop) async {
  final session = PosSession(
    MemorySecretStore(),
    clientFactory: (uri, fp, creds) => DeviceLanClient(
      transport: desktop,
      headers: const ApiHeaderBuilder(appVersion: 't'),
      kind: PosSession.kind,
      credentials: creds,
    ),
    holdsStoreFactory: (_) async => PosHoldsStore.memory(),
  );
  await session.pair(
    PairingPayload(
      version: 2,
      kind: PairingKind.pos,
      url: Uri.parse('https://192.168.1.10:8443'),
      code: 'ABCD2345',
      fingerprint: 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12',
      branchId: 3,
    ),
  );
  await session.login('cashier', 'pw');
  return session;
}

Future<void> _openShell(WidgetTester tester, {Object? permissions}) async {
  final desktop = _Office();
  if (permissions != null) desktop.policyExtra = {'permissions': permissions};
  final session = await _session(desktop);
  setSurface(tester, kPhone);
  await tester.pumpWidget(
    PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 'Test',
      home: PosShell(session: session, onOpenPairing: () {}),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _nav => find.byType(NavigationBar);
Finder _tab(String label) =>
    find.descendant(of: _nav, matching: find.text(label));
int get _tabCount =>
    find.descendant(of: _nav, matching: find.byType(NavigationDestination)).evaluate().length;

void main() {
  setUpAll(loadTestFonts);

  testWidgets('a cashier without either permission: no button, four tabs, '
      'navigation intact', (tester) async {
    await _openShell(tester, permissions: ['pos_sale', 'pos_payment_credit']);
    expect(find.byKey(_returnsButton), findsNothing);
    expect(_tabCount, 4);
    expect(_tab('Returns'), findsNothing);

    final order = [
      ('Held', find.byType(HoldsPage)),
      ('Shift', find.byType(ShiftPage)),
      ('Settings', find.byType(SettingsPage)),
    ];
    for (final (label, page) in order) {
      await tester.tap(_tab(label));
      await tester.pumpAndSettle();
      expect(page, findsOneWidget, reason: label);
      expect(find.byType(ReturnsPage), findsNothing);
      expect(tester.widget<NavigationBar>(_nav).selectedIndex, order.indexWhere((e) => e.$1 == label) + 1);
    }
    await tester.tap(_tab('Sale'));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(_nav).selectedIndex, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty permission list hides them too', (tester) async {
    await _openShell(tester, permissions: <String>[]);
    expect(find.byKey(_returnsButton), findsNothing);
    expect(_tabCount, 4);
  });

  for (final (name, grants) in <(String, List<String>)>[
    ('sales_return_create', ['sales_return_create']),
    ('pos_return', ['pos_return']),
    ('conditional pos_return', ['pos_return', 'cond:pos_return']),
    ('conditional sales_return_create only', ['cond:sales_return_create']),
  ]) {
    testWidgets('$name: button and tab shown; the button opens the returns tab', (
      tester,
    ) async {
      await _openShell(tester, permissions: grants);
      expect(_tabCount, 5);
      expect(_tab('Returns'), findsOneWidget);
      await tester.ensureVisible(find.byKey(_returnsButton));
      await tester.tap(find.byKey(_returnsButton));
      await tester.pumpAndSettle();
      expect(find.byType(ReturnsPage), findsOneWidget);
      expect(tester.widget<NavigationBar>(_nav).selectedIndex, 3);
      await tester.tap(_tab('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(tester.widget<NavigationBar>(_nav).selectedIndex, 4);
    });
  }

  testWidgets('no permission list in the reply (older office): shown as before', (
    tester,
  ) async {
    await _openShell(tester);
    expect(_tabCount, 5);
    expect(find.byKey(_returnsButton), findsOneWidget);
  });

  group('posReturnsVisible', () {
    test('lists', () {
      expect(posReturnsVisible(null), isTrue);
      expect(posReturnsVisible('weird'), isTrue);
      expect(posReturnsVisible(<String>[]), isFalse);
      expect(posReturnsVisible(['pos_sale']), isFalse);
      expect(posReturnsVisible(['pos_return']), isTrue);
      expect(posReturnsVisible(['cond:sales_return_create']), isTrue);
    });

    test('maps of code to state', () {
      expect(posReturnsVisible({'pos_return': 'allowed'}), isTrue);
      expect(posReturnsVisible({'pos_return': 'conditional'}), isTrue);
      expect(posReturnsVisible({'sales_return_create': true}), isTrue);
      expect(posReturnsVisible({'pos_return': 'denied', 'sales_return_create': false}), isFalse);
      expect(posReturnsVisible({'pos_sale': true}), isFalse);
      expect(posReturnsVisible({'pos_return': 42}), isTrue, reason: 'unknown state: no hiding');
    });
  });
}
