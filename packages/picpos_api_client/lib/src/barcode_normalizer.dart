/// Single source of truth for cleaning a scanned / typed barcode before an
/// exact-match lookup (desktop POS, LAN server route, phone cashier app).
///
/// Removes every whitespace and control character (scanner suffix CR / LF /
/// Tab, inner spaces), invisible direction/zero-width marks, and converts
/// Arabic-Indic (٠-٩) and Eastern-Arabic/Persian (۰-۹) digits to ASCII.
/// Case is left untouched: barcodes are compared exactly.
String normalizeScannedBarcode(String raw) {
  final out = StringBuffer();
  for (final unit in raw.runes) {
    if (unit >= 0x0660 && unit <= 0x0669) {
      out.writeCharCode(0x30 + unit - 0x0660);
    } else if (unit >= 0x06F0 && unit <= 0x06F9) {
      out.writeCharCode(0x30 + unit - 0x06F0);
    } else if (_isNoise(unit)) {
      continue;
    } else {
      out.writeCharCode(unit);
    }
  }
  return out.toString();
}

bool _isNoise(int c) =>
    c <= 0x20 ||
    (c >= 0x7F && c <= 0xA0) ||
    c == 0x200B || // zero-width space
    c == 0x200C ||
    c == 0x200D ||
    c == 0x200E || // LRM
    c == 0x200F || // RLM
    (c >= 0x202A && c <= 0x202E) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x2060 ||
    c == 0xFEFF; // BOM
