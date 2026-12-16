// CON-N 367: the manager-approval dialog opens ONLY for a refusal a manager can
// lift (`approval_required`). A user whose role grants the operation at all
// gets a plain message instead of a dialog that could never succeed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/l10n/user_facing_error.dart';
import 'package:picpos_pos/sales/pos_approval_gate.dart';
import 'package:picpos_pos/screens/pos_manager_approval.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

/// The two bodies the office sends for `lacks permission` (api_user_context).
const conditionalBody =
    '{"error":"User #5 lacks permission: pos_payment_credit (manager approval required)",'
    '"code":"approval_required"}';
const noGrantBody = '{"error":"User #5 lacks permission: pos_payment_credit"}';

M1PosApiError _refusal(int status, String body) =>
    M1PosApiError(ApiError.fromResponse(status, body));

class _Office implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://office.test');
  @override
  Future<ApiResponse> send(ApiRequest request) async => const ApiResponse(404, '{}');
  M1PosApiClient get api => M1PosApiClient(
        transport: this,
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
      );
}

void main() {
  setUpAll(loadTestFonts);

  group('posApprovalVerdict', () {
    test('conditional grant (code approval_required) asks a manager', () {
      expect(posApprovalVerdict(_refusal(403, conditionalBody)), PosApprovalVerdict.askManager);
    });

    test('no grant at all (no code field) is a role denial', () {
      expect(posApprovalVerdict(_refusal(403, noGrantBody)), PosApprovalVerdict.roleDenied);
    });

    test('an older office without the code field: the documented text fallback', () {
      const old = '{"error":"User #5 lacks permission: pos_payment_credit (manager approval required)"}';
      expect(posApprovalVerdict(_refusal(403, old)), PosApprovalVerdict.askManager);
    });

    test('the payment guard wording cannot tell the two apart: old behaviour (ask)', () {
      const wrapped = '{"error":"permission_denied:pos_payment_credit","code":"permission_denied",'
          '"permission":"pos_payment_credit"}';
      expect(posApprovalVerdict(_refusal(403, wrapped)), PosApprovalVerdict.askManager);
      expect(posApprovalVerdict(_refusal(403, '{"error":"permission_denied:pos_payment_credit"}')),
          PosApprovalVerdict.askManager);
    });

    test('other errors pass through unchanged', () {
      expect(posApprovalVerdict(_refusal(403, '{"error":"edition_not_enabled"}')), PosApprovalVerdict.passThrough);
      expect(posApprovalVerdict(_refusal(409, noGrantBody)), PosApprovalVerdict.passThrough);
      expect(posApprovalVerdict(_refusal(500, '{"error":"boom"}')), PosApprovalVerdict.passThrough);
      expect(posApprovalVerdict(_refusal(403, '{"error":"totals_mismatch"}')), PosApprovalVerdict.passThrough);
    });
  });

  group('withPosApproval', () {
    Future<(Object?, int)> run(WidgetTester tester, String body, {String lang = 'ar', int status = 403}) async {
      Object? thrown;
      var attempts = 0;
      late BuildContext captured;
      await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: Locale(lang)),
        title: (_) => 'Test',
        home: Builder(builder: (context) {
          captured = context;
          return Scaffold(
            body: TextButton(
              key: const Key('go'),
              onPressed: () => withPosApproval<String>(context, _Office().api, (proof) async {
                attempts++;
                throw _refusal(status, body);
              }).then<void>((_) {}, onError: (Object e) { thrown = e; }),
              child: const Text('go'),
            ),
          );
        }),
      ));
      await tester.tap(find.byKey(const Key('go')));
      await tester.pumpAndSettle();
      expect(captured.mounted, isTrue);
      return (thrown, attempts);
    }

    testWidgets('conditional grant: the dialog opens (and cancel rethrows the refusal)', (tester) async {
      final (thrown, attempts) = await run(tester, conditionalBody);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(thrown, isNull, reason: 'the dialog is still open');
      await tester.tap(find.widgetWithText(TextButton, 'إلغاء'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(attempts, 1);
    });

    for (final lang in ['ar', 'en']) {
      testWidgets('$lang: no grant: no dialog, a plain role message instead', (tester) async {
        final (thrown, attempts) = await run(tester, noGrantBody, lang: lang);
        expect(find.byType(AlertDialog), findsNothing);
        expect(attempts, 1, reason: 'no second try with a proof');
        expect(thrown, isA<M1PosApiError>());
        final error = thrown! as M1PosApiError;
        expect(error.code, posRoleDeniedCode);
        expect(error.error.status, 403, reason: 'callers still see a definite 4xx');
        // The text callers show for this error.
        late String text;
        await tester.pumpWidget(PicPosMaterialApp(
          settings: PicPosAppSettings(locale: Locale(lang)),
          title: (_) => 'Test',
          home: Builder(builder: (context) {
            text = userFacingError(context, error.code);
            return const SizedBox();
          }),
        ));
        expect(
          text,
          lang == 'ar'
              ? 'دورك لا يسمح بهذه العملية؛ راجع مدير النظام'
              : 'Your role does not allow this operation; ask your system administrator',
        );
        expect(text, isNot(contains(posRoleDeniedCode)));
      });
    }

    testWidgets('other failures keep their old path: rethrown unchanged, no dialog', (tester) async {
      final (thrown, _) = await run(tester, '{"error":"totals_mismatch"}', status: 409);
      expect(find.byType(AlertDialog), findsNothing);
      expect((thrown! as M1PosApiError).code, 'totals_mismatch');
    });
  });
}
