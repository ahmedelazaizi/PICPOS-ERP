// م-ح-19 / FYA-B: opening a fiscal year by hand has ONE path in lib/:
//   screen/repository -> FiscalYearActivationGate.take -> re-verification ->
//   AppDatabase.createFiscalYearWithActivation (lib/data/database/
//   fiscal_activation_store.dart) -> the only call of the database's
//   `createFiscalYear`.
//
// The AUTOMATIC creation paths are kept (owner decision 2: the automatic year
// stays; FYA-D marks it "pending activation" with a grace period, see
// fiscal_year_pending_test.dart). They are named and explained below, so a new
// automatic path cannot appear without this test being changed on purpose.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _norm(String p) => p.replaceAll('\\', '/');

/// The automatic (code-free) creation paths that exist today. Every file lists
/// WHY it may create a year without an activation code.
const Map<String, String> _kAutomaticPaths = {
  'lib/data/database/daos/accounting_fiscal_dao.dart':
      'defines ensureFiscalYear/_insertFiscalYear; closeFiscalYear opens the '
          'next year after a close (guarded by the close permission)',
  'lib/data/database/fiscal_year_pending.dart':
      'ensureAutoFiscalYear: the start-up self-heal (no year covers today -> '
          'the current calendar year), which marks the new year pending',
  'lib/data/database/daos/accounting_dao_reads.dart':
      'Lite: posting to a date inside +-1 year creates that calendar year',
  'lib/presentation/screens/setup_wizard/setup_persistence_riverpod.dart':
      'first-run wizard: the very first year at installation',
  'lib/services/setup/server_setup_writer.dart':
      'server setup: the first year at installation',
  'lib/data/database/database_seeder_postgres.dart':
      'PostgreSQL seeding: the first year',
  'lib/services/sync/strategies/fiscal_year_sync_strategy.dart':
      'a client pulls the host years (a copy, not a creation)',
};

/// `receiver.createFiscalYear(` call sites that are NOT the database, with the
/// reason each is fine.
const Map<String, Set<String>> _kNonDatabaseReceivers = {
  // IAccountingRepository: the repository takes the activation grant.
  'lib/presentation/screens/fiscal_year_screen.dart': {'repo'},
  // FYA-C: the activation dialog (createDirectly) creates the year it just
  // authorised through the same repository port, which takes the grant.
  'lib/presentation/widgets/fiscal_year_activation_dialog.dart': {'repo'},
  // The setup wizard port; its implementation calls ensureFiscalYear (first
  // year at installation, an automatic path above).
  'lib/presentation/screens/setup_wizard/setup_finish_runner.dart': {'p'},
};

const String _kStore = 'lib/data/database/fiscal_activation_store.dart';
const String _kRepo = 'lib/data/repositories/drift_accounting_repository.dart';

Map<String, List<String>> _libLines() {
  final out = <String, List<String>>{};
  for (final e in Directory('lib').listSync(recursive: true)) {
    if (e is! File || !e.path.endsWith('.dart')) continue;
    final rel = _norm(e.path);
    if (rel.endsWith('.g.dart') || rel.endsWith('.freezed.dart')) continue;
    out[rel] = e.readAsLinesSync();
  }
  return out;
}

bool _isComment(String line) => line.trimLeft().startsWith('//');

void main() {
  final files = _libLines();

  test('createFiscalYear( is called on the database only in the store', () {
    // A call is `createFiscalYear(` that is not a declaration (`Future<int>`
    // right before it). The receiver is the identifier before the dot, if any.
    final call = RegExp(r'(?<![\w$])(?:([A-Za-z_]\w*)\s*\.\s*)?createFiscalYear\(');
    final offenders = <String>[];
    var storeCalls = 0;
    files.forEach((rel, lines) {
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (_isComment(line)) continue;
        for (final m in call.allMatches(line)) {
          final before = line.substring(0, m.start);
          if (RegExp(r'Future<int>\s*$').hasMatch(before)) continue; // declaration
          final receiver = m.group(1) ?? '';
          if (rel == _kStore && receiver.isEmpty) {
            storeCalls++;
            continue;
          }
          if ((_kNonDatabaseReceivers[rel] ?? const {}).contains(receiver)) {
            continue;
          }
          offenders.add('$rel:${i + 1}  `${line.trim()}`');
        }
      }
    });
    expect(offenders, isEmpty,
        reason: 'createFiscalYear on the database belongs to '
            'createFiscalYearWithActivation only:\n${offenders.join('\n')}');
    expect(storeCalls, 1, reason: 'the store must call createFiscalYear once');
  });

  test('the private inserter stays inside the fiscal DAO', () {
    final bad = <String>[];
    files.forEach((rel, lines) {
      if (rel == 'lib/data/database/daos/accounting_fiscal_dao.dart') return;
      for (var i = 0; i < lines.length; i++) {
        if (!_isComment(lines[i]) && lines[i].contains('_insertFiscalYear(')) {
          bad.add('$rel:${i + 1}');
        }
      }
    });
    expect(bad, isEmpty);
  });

  test('every other year-creating call is a named automatic path', () {
    final creates = RegExp(
        r'ensureFiscalYear\(|into\((?:\w+\.)?fiscalYears\)\s*\.\s*insert');
    final unlisted = <String>[];
    final seen = <String>{};
    files.forEach((rel, lines) {
      for (var i = 0; i < lines.length; i++) {
        if (_isComment(lines[i]) || !creates.hasMatch(lines[i])) continue;
        seen.add(rel);
        if (!_kAutomaticPaths.containsKey(rel)) {
          unlisted.add('$rel:${i + 1}  `${lines[i].trim()}`');
        }
      }
    });
    expect(unlisted, isEmpty,
        reason: 'A new automatic year-creation path needs the owner decision '
            '(see _kAutomaticPaths):\n${unlisted.join('\n')}');
    // The list must not go stale: each named path still exists.
    final stale = _kAutomaticPaths.keys.where((k) => !seen.contains(k)).toList();
    expect(stale, isEmpty,
        reason: 'listed but no longer creating a year; drop it: $stale');
  });

  test('createFiscalYearWithActivation is called only by the repository', () {
    final bad = <String>[];
    files.forEach((rel, lines) {
      if (rel == _kStore) return;
      for (var i = 0; i < lines.length; i++) {
        if (!_isComment(lines[i]) &&
            lines[i].contains('createFiscalYearWithActivation(') &&
            rel != _kRepo) {
          bad.add('$rel:${i + 1}');
        }
      }
    });
    expect(bad, isEmpty);
    expect(files[_kRepo]!.join('\n'), contains('createFiscalYearWithActivation('));
  });

  test('the repository takes and requires the grant', () {
    final text = files[_kRepo]!.join('\n');
    expect(text, contains('FiscalYearActivationGate.take('));
    expect(text, contains('FiscalYearActivationRequired'));
    expect(text, contains('verifyGrant('));
  });

  test('test-only hooks are not used under lib/', () {
    final bad = <String>[];
    files.forEach((rel, lines) {
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (_isComment(l)) continue;
        if (rel != 'lib/core/fiscal_activation/fiscal_year_activation_gate.dart' &&
            l.contains('FiscalYearActivationGate.set(')) {
          bad.add('$rel:${i + 1}  FiscalYearActivationGate.set');
        }
        if (rel != _kStore && l.contains('afterUsedCheck')) {
          bad.add('$rel:${i + 1}  afterUsedCheck');
        }
      }
    });
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('FYA-D: the start-up self-heal and the year a close opens are marked', () {
    final startup = files['lib/data/database/database_startup.dart']!
        .where((l) => !_isComment(l))
        .join('\n');
    expect(startup, contains('ensureAutoFiscalYear('));
    expect(startup, isNot(contains('ensureFiscalYear(')),
        reason: 'the start-up year must go through the marking wrapper');
    final dao = files['lib/data/database/daos/accounting_fiscal_dao.dart']!
        .where((l) => !_isComment(l))
        .join('\n');
    expect(dao, contains('markAutoFiscalYearPending('));
  });

  test('FYA-D: Lite and the setup paths never mark a year', () {
    for (final rel in const [
      'lib/data/database/daos/accounting_dao_reads.dart',
      'lib/presentation/screens/setup_wizard/setup_persistence_riverpod.dart',
      'lib/services/setup/server_setup_writer.dart',
      'lib/data/database/database_seeder_postgres.dart',
    ]) {
      final text = files[rel]!.where((l) => !_isComment(l)).join('\n');
      expect(text, isNot(contains('markAutoFiscalYearPending')), reason: rel);
      expect(text, isNot(contains('ensureAutoFiscalYear')), reason: rel);
    }
  });

  test('FYA-D: a pending year is activated only through the service', () {
    final bad = <String>[];
    files.forEach((rel, lines) {
      if (rel == _kStore ||
          rel ==
              'lib/services/fiscal_activation/fiscal_year_activation_service.dart') {
        return;
      }
      for (var i = 0; i < lines.length; i++) {
        if (!_isComment(lines[i]) &&
            lines[i].contains('activatePendingFiscalYearWithCode(')) {
          bad.add('$rel:${i + 1}');
        }
      }
    });
    expect(bad, isEmpty);
    expect(
        files['lib/services/fiscal_activation/fiscal_year_activation_service.dart']!
            .join('\n'),
        contains('verifyGrant('));
  });

  test('only the activation service offers a grant', () {
    final bad = <String>[];
    files.forEach((rel, lines) {
      if (rel == 'lib/core/fiscal_activation/fiscal_year_activation_gate.dart' ||
          rel ==
              'lib/services/fiscal_activation/fiscal_year_activation_service.dart' ||
          rel == _kRepo) {
        return; // the repository only re-offers the grant it took, on a retry
      }
      for (var i = 0; i < lines.length; i++) {
        if (!_isComment(lines[i]) &&
            lines[i].contains('FiscalYearActivationGate.offer(')) {
          bad.add('$rel:${i + 1}');
        }
      }
    });
    expect(bad, isEmpty);
  });
}
