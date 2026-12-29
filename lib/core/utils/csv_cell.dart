/// CSV cell quoting + formula-injection guard (audit B DATA-007).
///
/// A cell that starts with `= + - @` TAB or CR is executed as a formula by Excel
/// / LibreOffice when the file is opened: prefix a `'` so it is shown as text.
/// Plain numbers (`-5`, `+3.5`) are left alone — they are data, and a `'`
/// would corrupt a re-import of a negative balance.
String escapeCsvCell(String value) {
  if (value.isNotEmpty &&
      '=+-@\t\r'.contains(value[0]) &&
      double.tryParse(value.trim()) == null) {
    value = "'$value";
  }
  if (value.contains(',') || value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}
