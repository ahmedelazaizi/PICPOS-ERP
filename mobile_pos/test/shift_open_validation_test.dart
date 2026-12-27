import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/shift_page.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

class _Office implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://office.test');
  final requests = <ApiRequest>[];

  /// The desktop has no drawer assigned to this cashier (LOCK-1).
  bool noDrawer = false;
  Iterable<ApiRequest> get opens => requests.where((r) => r.path == M1Routes.shiftOpen);

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.path == M1Routes.shiftCurrent) return const ApiResponse(200, '{"shift":null}');
    if (request.path == M1Routes.shiftOpen && noDrawer) {
      throw ApiError.fromResponse(422,
          '{"error":"cash_drawer_required","code":"cash_drawer_required","message":"-"}');
    }
    if (request.path == M1Routes.shiftOpen) {
      return ApiResponse(201, jsonEncode({
        'shiftGlobalId': 'shift-new',
        'status': 'open',
        'openingBalance': (request.body as Map)['openingBalance'],
        'shiftNumber': 13,
      }));
    }
    return const ApiResponse(404, '{"error":"not_found"}');
  }
}

Future<_Office> _show(WidgetTester tester, String lang) async {
  final office = _Office();
  await tester.pumpWidget(PicPosMaterialApp(
    settings: PicPosAppSettings(locale: Locale(lang)),
    title: (_) => 'Test',
    home: Scaffold(
      body: ShiftPage(
        apiOverride: M1PosApiClient(
          transport: office,
          headers: const ApiHeaderBuilder(appVersion: 'test'),
          credentials: const ApiCredentials(
            deviceId: 'device-1', deviceToken: 'token', sessionToken: 'session'),
        ),
        localStoreOverride: PosHoldsStore.memory(),
        ownerUserId: 5,
        branchId: 3,
        deviceId: 'device-1',
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return office;
}

const _msgEn = 'Enter the opening cash (0 if the drawer has none)';
const _msgAr = 'أدخل الرصيد الافتتاحي (صفراً إن لم يكن في الدرج نقد)';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('defect 361: an empty opening cash is NOT silent (message, no request)', (tester) async {
    final office = await _show(tester, 'en');
    expect(find.text(_msgEn), findsNothing);
    await tester.tap(find.text('Open shift'));
    await tester.pumpAndSettle();
    expect(find.text(_msgEn), findsOneWidget);
    expect(office.opens, isEmpty);
  });

  testWidgets('the message is Arabic in the Arabic app and clears when typing', (tester) async {
    await _show(tester, 'ar');
    await tester.tap(find.text('فتح الوردية'));
    await tester.pumpAndSettle();
    expect(find.text(_msgAr), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '0');
    await tester.pump();
    expect(find.text(_msgAr), findsNothing);
  });

  testWidgets('a negative value (entered past the formatter) shows the message too', (tester) async {
    final office = await _show(tester, 'en');
    tester.widget<TextField>(find.byType(TextField).first).controller!.text = '-5';
    await tester.tap(find.text('Open shift'));
    await tester.pumpAndSettle();
    expect(find.text(_msgEn), findsOneWidget);
    expect(office.opens, isEmpty);
  });

  testWidgets('an explicit 0 opens the shift with exactly 0', (tester) async {
    final office = await _show(tester, 'en');
    await tester.enterText(find.byType(TextField).first, '0');
    await tester.tap(find.text('Open shift'));
    await tester.pumpAndSettle();
    expect(office.opens, hasLength(1));
    expect((office.opens.single.body as Map)['openingBalance'], 0);
    expect(find.text(_msgEn), findsNothing);
  });

  testWidgets('LOCK-1: without an assigned drawer the cashier reads what to '
      'ask for, and the same request passes once it is assigned', (tester) async {
    final office = await _show(tester, 'ar');
    office.noDrawer = true;
    await tester.enterText(find.byType(TextField).first, '0');
    await tester.tap(find.text('فتح الوردية'));
    await tester.pumpAndSettle();
    expect(
        find.text('لا يوجد صندوق مخصّص لك: اطلب من المدير تخصيصه من '
            'إدارة الصناديق ← صناديق المستخدمين'),
        findsOneWidget);
    office.noDrawer = false;
    await tester.tap(find.text('فتح الوردية'));
    await tester.pumpAndSettle();
    expect(office.opens.map((r) => r.headers['x-idempotency-key']).toSet(),
        hasLength(1));
    expect(find.byKey(const Key('shift-message')), findsNothing);
  });

  testWidgets('a valid value is sent', (tester) async {
    final office = await _show(tester, 'en');
    await tester.enterText(find.byType(TextField).first, '32.5');
    await tester.tap(find.text('Open shift'));
    await tester.pumpAndSettle();
    expect((office.opens.single.body as Map)['openingBalance'], 32.5);
  });

  testWidgets('Arabic-Indic digits and the Arabic decimal separator are accepted', (tester) async {
    final office = await _show(tester, 'ar');
    await tester.enterText(find.byType(TextField).first, '٣٢٫٥');
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '32.5');
    await tester.tap(find.text('فتح الوردية'));
    await tester.pumpAndSettle();
    expect((office.opens.single.body as Map)['openingBalance'], 32.5);
  });

  testWidgets('letters are still refused by the formatter', (tester) async {
    await _show(tester, 'en');
    await tester.enterText(find.byType(TextField).first, '12a');
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
  });

  test('normalizeCashDigits', () {
    expect(normalizeCashDigits('١٢٣٫٤٥'), '123.45');
    expect(normalizeCashDigits('۱۲'), '12');
    expect(normalizeCashDigits('1٬000'), '1000');
    expect(normalizeCashDigits('7.5'), '7.5');
  });
}
