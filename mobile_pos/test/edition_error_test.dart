/// LITE-3e: a 403 `edition_not_enabled` from the host (Lite edition) reaches
/// the cashier as a plain sentence: not the raw code, not "no permission", not
/// the generic "something went wrong".
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/l10n/strings.dart';
import 'package:picpos_pos/l10n/user_facing_error.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _body =
    '{"error":"edition_not_enabled","code":"edition_not_enabled","module":"accounting","edition":"lite"}';

void main() {
  setUpAll(loadTestFonts);
  setUp(() => userFacingErrorShowsDetail = false);
  tearDown(() => userFacingErrorShowsDetail = true);

  group('posErrorCode', () {
    test('the edition refusal keeps its own code, not permission_denied', () {
      expect(posErrorCode(ApiError.fromResponse(403, _body)), 'edition_not_enabled');
    });

    test('an ordinary 403 is still permission_denied; device_scope is unchanged', () {
      expect(posErrorCode(ApiError.fromResponse(403, '{"error":"permission_denied"}')), 'permission_denied');
      expect(posErrorCode(ApiError.fromResponse(403, '{"error":"device_scope"}')), 'device_scope');
    });
  });

  for (final c in [(const Locale('ar'), 'هذه الميزة ليست ضمن باقتك الحالية'), (const Locale('en'), 'This feature is not part of your current plan')]) {
    testWidgets('edition_not_enabled reads as a sentence in ${c.$1.languageCode}', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: c.$1),
        title: (_) => 'Test',
        home: Builder(builder: (cx) {
          context = cx;
          return const SizedBox();
        }),
      ));
      final unknown = Tr(S.table, c.$1)('err_unknown');
      final denied = Tr(S.table, c.$1)('err_permission_denied');
      for (final text in [
        S.errorText(context, posErrorCode(ApiError.fromResponse(403, _body))),
        userFacingError(context, 'edition_not_enabled'),
        userFacingError(context, 'EDITION_NOT_ENABLED'),
      ]) {
        expect(text, c.$2);
        expect(text, isNot(unknown));
        expect(text, isNot(denied));
        expect(text, isNot(contains('edition_not_enabled')));
      }
    });
  }
}
