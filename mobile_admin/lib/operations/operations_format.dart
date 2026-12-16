import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/command_strings.dart';

/// The Arabic/English name of a command type; a type this app does not know
/// is shown as the office wrote it, never hidden.
String operationTypeText(Tr t, String type) {
  final key = 'opTy_$type';
  return _has(t, key) ? t(key) : type;
}

/// Badge text of a status. [reason] `cancelled` reads «أُلغي» (the cloud stores
/// a cancel as `expired`). A name this app does not know is shown as it is.
String operationStatusText(Tr t, String status, {String? reason}) {
  if (status == 'expired' && reason == 'cancelled') return t('opSt_cancelled');
  final key = 'opSt_$status';
  return _has(t, key) ? t(key) : status;
}

bool _has(Tr t, String key) => t(key) != key;

/// Reason text: the desktop's rejection code in words when known, else as is.
String? operationReasonText(Tr t, String? reason) {
  if (reason == null || reason.isEmpty) return null;
  if (reason == 'cancelled') return t('cmd_cancelled');
  final key = commandReasonKey(reason);
  return key == null ? reason : t(key);
}

/// The record reference of a command (`draftId`, `requestId`, ...), if any.
String? operationRef(Map<String, Object?> params) {
  for (final k in const ['draftId', 'requestId', 'runId', 'entryId']) {
    final v = params[k];
    if (v != null && '$v'.isNotEmpty) return '$v';
  }
  return null;
}

String? operationBranch(Tr t, Map<String, Object?> params) {
  final b = params['branchId'];
  return b == null ? null : t('opBranchN', {'n': b});
}

String two(int v) => v.toString().padLeft(2, '0');

String timeText(DateTime at) {
  final l = at.toLocal();
  return '${two(l.hour)}:${two(l.minute)}';
}

String stampText(DateTime at) {
  final l = at.toLocal();
  return '${l.year}-${two(l.month)}-${two(l.day)} ${timeText(at)}';
}

/// «٥ يناير ٢٠٢٦»-style heading of a day group (month names from the table).
String dayHeading(Tr t, DateTime at, DateTime now) {
  final l = at.toLocal(), n = now.toLocal();
  if (l.year == n.year && l.month == n.month && l.day == n.day) {
    return t('opToday');
  }
  return t('opDay', {'d': l.day, 'm': t('opM${l.month}'), 'y': l.year});
}
