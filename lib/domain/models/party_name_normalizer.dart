/// Normalizes party names for duplicate warnings, without changing stored names.
///
/// Rules: Latin case ignored; tashkeel and tatweel removed; أ/إ/آ -> ا;
/// ة -> ه; ى -> ي; any whitespace run (incl. NBSP) -> one space; trimmed.
///
/// Single pass over the code units (no regex): the duplicate search normalizes
/// every active party name, so this runs tens of thousands of times per check.
String normalizePartyName(String name) {
  final out = StringBuffer();
  var pendingSpace = false;
  for (final unit in name.codeUnits) {
    if ((unit >= 0x064b && unit <= 0x065f) || unit == 0x0670 || unit == 0x0640) {
      continue;
    }
    if (_isSpace(unit)) {
      pendingSpace = out.isNotEmpty;
      continue;
    }
    if (pendingSpace) {
      out.writeCharCode(0x20);
      pendingSpace = false;
    }
    out.writeCharCode(switch (unit) {
      0x0622 || 0x0623 || 0x0625 => 0x0627,
      0x0629 => 0x0647,
      0x0649 => 0x064a,
      _ => unit,
    });
  }
  return out.toString().toLowerCase();
}

bool _isSpace(int c) =>
    c == 0x20 ||
    (c >= 0x09 && c <= 0x0d) ||
    c == 0xa0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200a) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x202f ||
    c == 0x205f ||
    c == 0x3000 ||
    c == 0xfeff;
