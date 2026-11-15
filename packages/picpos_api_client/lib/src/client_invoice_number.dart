/// Shared desktop/phone stamp: print the number the server will store when free.
String stampClientInvoiceNumber(
  String clientNumber, {
  String? branchCode,
  String? ipSuffix,
  int? terminalId,
}) {
  if (branchCode != null && branchCode.isNotEmpty) {
    final terminalPrefix = terminalId == null
        ? '$branchCode-'
        : '$branchCode-T$terminalId-';
    return clientNumber.startsWith(terminalPrefix)
        ? clientNumber
        : '$terminalPrefix$clientNumber';
  }
  return clientNumber.startsWith('CLT')
      ? clientNumber
      : 'CLT${ipSuffix ?? '00'}-$clientNumber';
}
