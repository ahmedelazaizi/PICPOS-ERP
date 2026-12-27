import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../l10n/strings.dart';
import '../l10n/user_facing_error.dart';
import '../session/pos_session.dart';

/// The message of a failed table write. The main's own sentence is shown only
/// for a refusal that the code alone does not explain. A transport failure
/// does not say whether the main executed it.
String tableErrorText(BuildContext context, Object failure) {
  final t = S.of(context);
  final code = posErrorCode(failure);
  if (failure is M1PosApiError &&
      (code == 'table_transition_rejected' || code == 'validation_failed')) {
    final sentence = failure.error.message;
    if (sentence != null && sentence.isNotEmpty) return sentence;
  }
  return tableCodeText(context, code, offline: t('tablesOutcomeUnknown'));
}

/// [offline] is what a transport failure means for the caller.
String tableCodeText(
  BuildContext context,
  String code, {
  required String offline,
}) => switch (code) {
  'network' => offline,
  // A route the main does not have.
  'not_found' => S.errorText(context, 'host_too_old'),
  _ => userFacingError(context, code),
};
