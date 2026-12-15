// CON-C: the desktop now answers an unexpected execution error with the final
// rejection `execution_failed` (and a missing cash safe with `no_cash_safe`).
// The phone must show plain Arabic for both, never the raw code.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/l10n/command_strings.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

void main() {
  test('both new codes are documented rejection codes', () {
    expect(CommandRejectCodes.executionFailed, 'execution_failed');
    expect(CommandRejectCodes.noCashSafe, 'no_cash_safe');
    expect(CommandRejectCodes.all, contains('execution_failed'));
    expect(CommandRejectCodes.all, contains('no_cash_safe'));
  });

  test('every documented rejection code has Arabic and English text', () {
    for (final code in CommandRejectCodes.all) {
      final key = commandReasonKey(code);
      expect(key, isNotNull, reason: 'no text for $code');
      final (ar, en) = commandStrings[key]!;
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(ar), isTrue, reason: code);
      expect(en, isNotEmpty, reason: code);
      expect(ar, isNot(contains(code)), reason: 'raw code shown: $code');
      expect(en, isNot(contains(code)), reason: 'raw code shown: $code');
    }
  });

  test('execution_failed tells the user to check the activity log', () {
    final (ar, _) = commandStrings[commandReasonKey('execution_failed')!]!;
    expect(ar, contains('تعذّر تنفيذ الأمر على جهاز المكتب'));
    expect(ar, contains('سجل النشاط'));
  });

  test('a code an older phone does not know has no text (generic fallback)', () {
    expect(commandReasonKey('some_future_code'), isNull);
  });
}
