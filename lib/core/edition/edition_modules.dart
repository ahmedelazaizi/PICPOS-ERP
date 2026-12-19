import 'edition_state.dart';

const String kModuleEInvoiceJo = 'einvoice_jo';

bool hasModule(String code) {
  final entitlement = EditionState.current;
  return entitlement.source == EntitlementSource.license &&
      entitlement.modules.contains(code);
}
