import 'package:picpos_api_client/picpos_api_client.dart'
    show normalizeScannedBarcode;

/// Single plug-in point for barcode normalisation used by
/// `UnifiedProductSearchField`. Today it delegates to the shared scanner
/// normaliser; when the canonical barcode resolver lands, only this function
/// changes.
String normalizeUnifiedSearchBarcode(String raw) =>
    normalizeScannedBarcode(raw).toLowerCase();
