// Reads the issued-licences ledger (issued_licenses.csv). The ledger holds the
// date, edition, machine id, reference and a short fingerprint only; it never
// contains a licence, so nothing here can display one.

import 'dart:io';

class LedgerEntry {
  const LedgerEntry({
    required this.rawDate,
    required this.issuedAtUtc,
    required this.edition,
    required this.machineId,
    required this.reference,
    required this.fingerprint,
  });

  final String rawDate;
  final DateTime? issuedAtUtc;
  final String edition;
  final String machineId;
  final String reference;
  final String fingerprint;

  /// "2026-01-31 14:05" (UTC), or the raw text when it is not a date.
  String get dateLabel {
    final d = issuedAtUtc;
    if (d == null) return rawDate;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}

class LedgerReadResult {
  const LedgerReadResult({this.entries = const [], this.error});
  final List<LedgerEntry> entries;
  final String? error;
}

/// Splits one CSV record honouring double quotes (RFC 4180 style).
List<String> splitCsvLine(String line) {
  final fields = <String>[];
  final cur = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cur.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      fields.add(cur.toString());
      cur.clear();
    } else {
      cur.write(c);
    }
  }
  fields.add(cur.toString());
  return fields;
}

/// The issuer prefixes a risky leading character with an apostrophe when it
/// writes a CSV cell; undo that for display.
String _unguard(String v) =>
    RegExp(r"^'[=+\-@\t\r]").hasMatch(v) ? v.substring(1) : v;

LedgerReadResult readLedger(String path) {
  final file = File(path);
  try {
    if (!file.existsSync()) return const LedgerReadResult();
    final lines = file.readAsLinesSync();
    final entries = <LedgerEntry>[];
    for (final line in lines.skip(1)) {
      if (line.trim().isEmpty) continue;
      final f = splitCsvLine(line);
      if (f.length < 5) continue;
      entries.add(LedgerEntry(
        rawDate: f[0],
        issuedAtUtc: DateTime.tryParse(f[0])?.toUtc(),
        edition: f[1],
        machineId: _unguard(f[2]),
        reference: _unguard(f[3]),
        fingerprint: f[4],
      ));
    }
    entries.sort((a, b) => (b.issuedAtUtc ?? DateTime(0))
        .compareTo(a.issuedAtUtc ?? DateTime(0)));
    return LedgerReadResult(entries: entries);
  } on Object {
    return const LedgerReadResult(error: 'تعذّرت قراءة ملف السجل.');
  }
}
