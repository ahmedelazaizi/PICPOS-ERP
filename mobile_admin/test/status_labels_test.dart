// CON-AD guard: every command status the operations screens print by `.name`
// has a translation, in both languages (a missing key would show the English
// identifier raw).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/l10n/strings.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show RemoteStatus;

void main() {
  for (final status in RemoteStatus.values) {
    test('RemoteStatus.${status.name} has opSt_ text in ar and en', () {
      final key = 'opSt_${status.name}';
      expect(S.table.entries.containsKey(key), isTrue, reason: 'add "$key" to operations_strings.dart');
      for (final ar in [true, false]) {
        expect(S.table.lookup(key, ar: ar).trim(), isNotEmpty);
      }
    });
  }

  test('a cancelled command (cancelled expiry) has its own text', () {
    expect(S.table.entries.containsKey('opSt_cancelled'), isTrue);
  });
}
