import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/returns_page.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

class _ReturnsDesktop implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://returns.test');
  final requests = <ApiRequest>[];
  bool approvalRequired = false;
  bool offline = false;
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (offline) throw ApiError.network(StateError('offline'));
    if (request.method == 'GET') {
      return ApiResponse(200, jsonEncode({'sales': [
      {'id': 1, 'invoiceNumber': 'B1-T7-POS-1', 'invoiceDate': '2026-11-15',
        'customerName': 'أمينة', 'customerId': 4,
        'items': [{'id': 9, 'productId': 11, 'name': 'حليب', 'quantity': 2, 'unitPrice': 10, 'total': 20}]},
    ]}));
    }
    if (request.path == '/api/approvals/grant') return const ApiResponse(200, '{"proof":"signed-proof"}');
    if (approvalRequired && request.headers['X-Approval-Proof'] != 'signed-proof') {
      throw ApiError.fromResponse(403, '{"error":"User #5 lacks permission: sales_return_create (manager approval required)","code":"approval_required"}');
    }
    return const ApiResponse(200, '{"success":true,"serverId":2}');
  }
  M1PosApiClient get api => M1PosApiClient(transport: this,
    headers: const ApiHeaderBuilder(appVersion: 'test'), credentials: const ApiCredentials(
      deviceId: 'returns-device', deviceToken: 'token', sessionToken: 'session'));
}

void main() {
  setUpAll(loadTestFonts);
  testWidgets('DEFECT-062 search, quantities, reason and manager proof reach return route', (tester) async {
    final desktop = _ReturnsDesktop()..approvalRequired = true;
    await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 'Test', home: Scaffold(body: ReturnsPage(apiOverride: desktop.api))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'امينه');
    await tester.pumpAndSettle();
    expect(find.text('B1-T7-POS-1'), findsOneWidget);
    await tester.tap(find.text('B1-T7-POS-1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '١');
    await tester.enterText(find.byType(TextField).last, 'Damaged');
    await tester.tap(find.text('Confirm return'));
    // The in-flight return keeps its progress indicator active behind approval.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('You lack permission. An authorised manager must approve.'), findsOneWidget);
    final inputs = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(inputs.first, 'manager');
    await tester.enterText(inputs.last, 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Request manager approval'));
    await tester.pumpAndSettle();
    final submitted = desktop.requests.where((r) => r.path == M1Routes.returns).last;
    expect(submitted.headers['X-Approval-Proof'], 'signed-proof');
    expect(submitted.body, containsPair('reason', 'Damaged'));
    expect((submitted.body as Map)['items'], [{'id': 9, 'quantity': 1.0}]);
    expect(find.text('Return recorded on the server'), findsOneWidget);
  });

  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('return invoice selection fits $locale at $scale', (tester) async {
        setSurface(tester, kPhone);
        final desktop = _ReturnsDesktop();
        await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: Locale(locale)),
          title: (_) => 'Test', home: MediaQuery(data: MediaQueryData(textScaler: TextScaler.linear(scale), size: kPhone),
            child: Scaffold(body: ReturnsPage(apiOverride: desktop.api)))));
        await tester.pumpAndSettle();
        await tester.tap(find.text('B1-T7-POS-1'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('offline returns show a server-required error and cannot submit', (tester) async {
    final desktop = _ReturnsDesktop()..offline = true;
    await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 'Test', home: Scaffold(body: ReturnsPage(apiOverride: desktop.api))));
    await tester.pumpAndSettle();
    expect(find.text('Returns require the server and are never queued offline.'), findsWidgets);
    expect(desktop.requests.where((r) => r.method == 'POST'), isEmpty);
  });
}
