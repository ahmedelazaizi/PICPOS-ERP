import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/pos_manager_approval.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

/// The office answers `{error:'<text>', code:'<code>'}` (api_approval_handler).
class _Office implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://office.test');
  int status = 401;
  String body = '{}';
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.path == '/api/approvals/grant') {
      if (status == 200) return const ApiResponse(200, '{"proof":"p"}');
      throw ApiError.fromResponse(status, body);
    }
    return const ApiResponse(404, '{}');
  }

  M1PosApiClient get api => M1PosApiClient(
    transport: this,
    headers: const ApiHeaderBuilder(appVersion: 'test'),
    credentials: const ApiCredentials(
      deviceId: 'd', deviceToken: 't', sessionToken: 's'),
  );
}

Future<void> _openDialog(WidgetTester tester, _Office office, String lang) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(PicPosMaterialApp(
    settings: PicPosAppSettings(locale: Locale(lang)),
    title: (_) => 'Test',
    home: Builder(builder: (context) => Scaffold(
      body: TextButton(
        key: const Key('go'),
        onPressed: () => withPosApproval<String>(context, office.api, (proof) async {
          if (proof == null) {
            throw M1PosApiError(ApiError.fromResponse(
              403, '{"error":"User #5 lacks permission: pos_payment_credit (manager approval required)","code":"approval_required"}'));
          }
          return 'done';
        }).then((_) {}, onError: (_) {}),
        child: const Text('go'),
      ),
    )),
  ));
  await tester.tap(find.byKey(const Key('go')));
  await tester.pumpAndSettle();
}

Future<String> _submit(WidgetTester tester) async {
  final inputs = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
  await tester.enterText(inputs.first, 'manager');
  await tester.enterText(inputs.last, 'not-a-real-password');
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
  return tester.widget<Text>(find.byKey(const Key('approval-error'))).data!;
}

String _wire(String code, String text, [String extra = '']) =>
    '{"error":"$text","code":"$code"$extra}';

void main() {
  setUpAll(loadTestFonts);

  // (status, code, raw server text, English message)
  final cases = <(int, String, String, String)>[
    (401, 'invalid_credentials', 'Invalid credentials', 'The manager’s credentials are incorrect'),
    (403, 'self_approval', 'You cannot approve your own action', 'You cannot approve your own operation'),
    (403, 'approver_not_authorised', 'Approver lacks authority for this operation', 'This user is not allowed to approve'),
    (403, 'branch_access_denied', 'Approver has no access to this branch', 'This manager has no access to this branch'),
    (403, 'password_change_required', 'Approver must change the temporary password', 'The manager’s password is temporary and must be changed first'),
    (503, 'not_ready', 'Session auth not ready', 'The server is not ready. Try again shortly'),
    (401, 'session_required', 'Missing or invalid X-Session-Token', 'The cashier session has ended. Sign in again'),
  ];

  for (final (status, code, raw, english) in cases) {
    testWidgets('approval refusal $code shows its own message, not the raw text', (tester) async {
      final office = _Office()..status = status..body = _wire(code, raw);
      await _openDialog(tester, office, 'en');
      final shown = await _submit(tester);
      expect(shown, english);
      expect(shown, isNot(contains(raw)));
      expect(shown, isNot(contains(code)));
      expect(shown, isNot(contains('Approval failed')),
          reason: 'the single generic message is gone for known reasons');
    });
  }

  testWidgets('every known refusal has a DIFFERENT message', (tester) async {
    final seen = <String>{};
    for (final (status, code, raw, _) in cases) {
      final office = _Office()..status = status..body = _wire(code, raw);
      await _openDialog(tester, office, 'en');
      seen.add(await _submit(tester));
    }
    final locked = _Office()
      ..status = 429
      ..body = _wire('locked_out', 'x', ',"retryAfterSeconds":840');
    await _openDialog(tester, locked, 'en');
    seen.add(await _submit(tester));
    expect(seen.length, cases.length + 1);
  });

  testWidgets('locked_out with retryAfterSeconds=840 says 14 minutes (en)', (tester) async {
    final office = _Office()
      ..status = 429
      ..body = _wire('locked_out', 'Too many attempts, try again later', ',"retryAfterSeconds":840');
    await _openDialog(tester, office, 'en');
    expect(await _submit(tester),
        'Approval is temporarily locked after too many attempts. Try again in 14 minutes');
  });

  testWidgets('locked_out with retryAfterSeconds=840 says 14 دقيقة (ar)', (tester) async {
    final office = _Office()
      ..status = 429
      ..body = _wire('locked_out', 'Too many attempts, try again later', ',"retryAfterSeconds":840');
    await _openDialog(tester, office, 'ar');
    final shown = await _submit(tester);
    expect(shown, contains('14 دقيقة'));
    expect(shown, contains('مقفل مؤقتاً'));
  });

  testWidgets('seconds round UP to whole minutes (61s -> 2 minutes)', (tester) async {
    final office = _Office()
      ..status = 429
      ..body = _wire('locked_out', 'x', ',"retryAfterSeconds":61');
    await _openDialog(tester, office, 'en');
    expect(await _submit(tester), contains('in 2 minutes'));
  });

  testWidgets('an OLD office reply without retryAfterSeconds still reads: "shortly"', (tester) async {
    final office = _Office()
      ..status = 429
      ..body = _wire('locked_out', 'Too many attempts, try again later');
    await _openDialog(tester, office, 'en');
    expect(await _submit(tester),
        'Approval is temporarily locked after too many attempts. Try again shortly');
    final ar = _Office()
      ..status = 429
      ..body = _wire('locked_out', 'Too many attempts, try again later');
    await _openDialog(tester, ar, 'ar');
    expect(await _submit(tester), contains('بعد قليل'));
  });

  testWidgets('an unknown code keeps the generic message', (tester) async {
    final office = _Office()..status = 500..body = _wire('boom', 'Failed');
    await _openDialog(tester, office, 'en');
    expect(await _submit(tester), startsWith('Approval failed'));
  });

  testWidgets('the legacy {error:code} body still maps (no code field)', (tester) async {
    final office = _Office()..status = 403..body = '{"error":"self_approval"}';
    await _openDialog(tester, office, 'en');
    expect(await _submit(tester), 'You cannot approve your own operation');
  });

  testWidgets('the fields are named and the helper line says it is the office password', (tester) async {
    await _openDialog(tester, _Office(), 'ar');
    expect(find.text('اسم مستخدم المدير'), findsOneWidget);
    expect(find.text('كلمة مرور المدير في المكتب'), findsOneWidget);
    expect(find.text('هي كلمة مرور المكتب نفسها، لا رمز الجوال ولا رمز القفل'), findsOneWidget);
  });
}
