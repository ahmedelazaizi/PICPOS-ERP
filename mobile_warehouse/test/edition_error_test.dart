/// LITE-3e: a 403 `edition_not_enabled` from the host (Lite edition) reaches
/// the storekeeper as a plain sentence: not the raw code, not "no permission",
/// not the generic "unknown error".
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_warehouse/l10n/strings.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/session/wh_session.dart';

const _body =
    '{"error":"edition_not_enabled","code":"edition_not_enabled","module":"accounting","edition":"lite"}';

void main() {
  group('errorCode', () {
    test('the edition refusal keeps its own code, not permission_denied', () {
      expect(errorCode(ApiError.fromResponse(403, _body)), 'edition_not_enabled');
      expect(kDomainCodes, contains('edition_not_enabled'));
    });

    test('an ordinary 403 is still permission_denied; device_scope is unchanged', () {
      expect(errorCode(ApiError.fromResponse(403, '{"error":"permission_denied"}')), 'permission_denied');
      expect(errorCode(ApiError.fromResponse(403, '{"error":"device_scope"}')), 'device_scope');
    });
  });

  for (final c in [(const Locale('ar'), 'هذه الميزة ليست ضمن باقتك الحالية'), (const Locale('en'), 'This feature is not part of your current plan')]) {
    testWidgets('edition_not_enabled reads as a sentence in ${c.$1.languageCode}', (tester) async {
      late String text;
      await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: c.$1),
        title: (_) => 'Test',
        home: Builder(builder: (cx) {
          text = S.errorText(cx, errorCode(ApiError.fromResponse(403, _body)));
          return const SizedBox();
        }),
      ));
      expect(text, c.$2);
      expect(text, isNot(contains('edition_not_enabled')));
    });
  }
}
