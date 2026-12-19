import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/core/edition/edition_modules.dart';
import 'package:picpos_erp/core/edition/edition_state.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_activation_policy.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_credentials_store.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';

class MemoryCredentials implements JoCredentialsStore {
  MemoryCredentials(this.credentials);
  JoCredentials? credentials;
  @override
  Future<JoCredentials?> read() async => credentials;
  @override
  Future<void> save(JoCredentials c) async => credentials = c;
  @override
  Future<void> clear() async => credentials = null;
}

void main() {
  final original = EditionState.current;
  tearDown(() => EditionState.current = original);
  const credentials = JoCredentials(clientId: 'id', clientSecret: 'secret');

  for (final licensed in [false, true]) {
    for (final mode in JoMode.values) {
      for (final present in [false, true]) {
        for (final open in [false, true]) {
          test('permit: license=$licensed mode=$mode credentials=$present gate=$open', () async {
            EditionState.current = LicenseEntitlement(
              edition: 'full',
              modules: licensed ? [kModuleEInvoiceJo] : [],
              source: EntitlementSource.license,
            );
            final decision = await evaluateJoActivation(
              modeSetting: mode.name,
              credentialsStore: MemoryCredentials(present ? credentials : null),
              gate: EInvoiceGate(
                profile: EInvoiceGate.off.profile,
                masterOn: open,
                effective: open,
                canTransmit: open,
                reason: open ? EInvoiceGateReason.ok : EInvoiceGateReason.masterOff,
              ),
              isHost: () => true,
            );
            expect(decision.permit != null,
                licensed && mode == JoMode.send && present && open);
          });
        }
      }
    }
  }

  test('client cannot obtain a permit with all other conditions satisfied', () async {
    EditionState.current = const LicenseEntitlement(
      edition: 'full', modules: [kModuleEInvoiceJo], source: EntitlementSource.license);
    final gate = EInvoiceGate(
      profile: EInvoiceGate.off.profile, masterOn: true, effective: true,
      canTransmit: true, reason: EInvoiceGateReason.ok);
    final decision = await evaluateJoActivation(
      modeSetting: 'send', credentialsStore: MemoryCredentials(credentials),
      gate: gate, isHost: () => false);
    expect(decision.permit, isNull);
  });

  test('missing mode stays off; new licensed default is validate', () {
    expect(parseJoMode(null), JoMode.off);
    expect(parseJoMode('invalid'), JoMode.off);
    expect(defaultJoMode(licensed: true), JoMode.validate);
    expect(defaultJoMode(licensed: false), JoMode.off);
  });

  test('mode descends but cannot be written through settings API', () {
    expect(kEInvoiceControlSettingKeys, contains(kEInvoiceJoModeSettingKey));
    expect(isEditionConfigSettingKey(kEInvoiceJoModeSettingKey), isTrue);
    expect(isHostOwnedSettingKey(kEInvoiceJoModeSettingKey), isFalse);
  });

  test('non-license entitlement cannot grant a module', () {
    EditionState.current = const LicenseEntitlement(
      edition: 'full', modules: [kModuleEInvoiceJo], source: EntitlementSource.fullBuild);
    expect(hasModule(kModuleEInvoiceJo), isFalse);
  });
}
