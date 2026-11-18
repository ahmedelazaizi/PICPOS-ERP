// Edition gate B-1b: EditionState resolution (RC1: always full).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/edition_state.dart';
import 'package:picpos_erp/core/edition/license_claims.dart';

void main() {
  test('E1 no claims, not full build => full/trial', () {
    final e = EditionState.resolve(claims: null, fullBuild: false);
    expect(e.edition, 'full');
    expect(e.source, EntitlementSource.trial);
    expect(e.modules, isEmpty);
  });

  test('E2 verified claims => full/license with licenseId', () {
    final e = EditionState.resolve(
      claims: LicenseClaims(
        v: 2,
        machineId: 'M',
        issuedAt: DateTime.utc(2026),
        edition: 'full',
        modules: const ['reports'],
        licenseId: 'L-9',
      ),
      fullBuild: false,
    );
    expect(e.edition, 'full');
    expect(e.source, EntitlementSource.license);
    expect(e.modules, ['reports']);
    expect(e.licenseId, 'L-9');
  });

  test('E3 full build => full/fullBuild', () {
    final e = EditionState.resolve(fullBuild: true);
    expect(e.edition, 'full');
    expect(e.source, EntitlementSource.fullBuild);
  });

  test('E4 static default is full/trial', () {
    expect(EditionState.current.edition, 'full');
    expect(EditionState.current.source, EntitlementSource.trial);
  });

  test('[EDITION] line is separate from the pinned [TRIAL] line', () {
    final line = EditionState.current.logLine();
    expect(line, '[EDITION] edition=full source=trial');
    expect(line, isNot(contains('[TRIAL]')));
  });
}
