// CON-AD guard: the string tables carry no «قيد الإنشاء / قريباً» placeholder
// text and no `*Coming` key, except the explicit, reasoned allow-list below.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// key -> why it may stay. Read from the source on purpose: the tables are
/// merged maps, and a dead key must still be visible here.
const _allowed = <String, String>{
  // Dead since CON-S (every tab is real); kept because
  // user_facing_strings_test.dart still pins their wording. Not shown anywhere.
  'comingTitle': 'unused; pinned by user_facing_strings_test',
  'approvalsComing': 'unused; pinned by user_facing_strings_test',
  'reportsComing': 'unused; pinned by user_facing_strings_test',
  'operationsComing': 'unused; pinned by user_facing_strings_test',
  'notificationsComing': 'unused; pinned by user_facing_strings_test',
  'previewOnly': 'pairing preview banner; pinned by user_facing_strings_test',
};

final _key = RegExp(r"^\s*'([A-Za-z0-9_]+)'\s*:\s*\(", multiLine: true);
final _phrase = RegExp('قيد الإنشاء|قريباً|قريبًا|coming soon|under construction', caseSensitive: false);

void main() {
  test('no unlisted «coming soon» key or text in lib/l10n', () {
    final offenders = <String>[];
    for (final f in Directory('lib/l10n').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      final starts = _key.allMatches(src).toList();
      for (var i = 0; i < starts.length; i++) {
        final key = starts[i].group(1)!;
        final body = src.substring(starts[i].start, i + 1 < starts.length ? starts[i + 1].start : src.length);
        if ((key.endsWith('Coming') || _phrase.hasMatch(body)) && !_allowed.containsKey(key)) {
          offenders.add('${f.path.replaceAll('\\', '/')}: $key');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'remove it, or allow-list it with a reason:\n${offenders.join('\n')}');
  });

  test('every allow-list entry still exists (no stale exceptions)', () {
    final all = Directory('lib/l10n')
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.readAsStringSync())
        .join('\n');
    for (final key in _allowed.keys) {
      expect(all, contains("'$key'"), reason: '"$key" is gone: drop it from the allow-list');
    }
  });
}
