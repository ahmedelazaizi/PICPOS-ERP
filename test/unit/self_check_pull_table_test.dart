import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/deployment/self_check.dart';

void main() {
  test('setup self-check pulls a table the server actually allows '
      '(the old probe asked for `settings` => 403 => "pull refused")', () {
    final src = File('lib/services/api/routes/api_sync_pull_tables.dart')
        .readAsStringSync();
    final start = src.indexOf('_syncPullTables = <String>{');
    final end = src.indexOf('};', start);
    final allow = src.substring(start, end);
    expect(allow.contains("'$kSelfCheckPullTable'"), isTrue,
        reason: 'probe table must be in the /api/sync/pull allowlist');
    expect(allow.contains("'settings'"), isFalse,
        reason: 'documents why the old probe was always refused');
    final trans = src.indexOf('_transactionalPullTables = <String>{');
    final transEnd = src.indexOf('};', trans);
    expect(src.substring(trans, transEnd).contains("'$kSelfCheckPullTable'"),
        isFalse, reason: 'must not need a session token before login');
  });

  test('the provisioning self-check uses that constant', () {
    final src = File('lib/presentation/screens/first_run/provisioning_providers.dart')
        .readAsStringSync();
    expect(src.contains('fetchDelta(kSelfCheckPullTable'), isTrue);
    expect(src.contains("fetchDelta('settings'"), isFalse);
  });
}
