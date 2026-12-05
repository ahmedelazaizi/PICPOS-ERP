// Generator for packages/picpos_permissions (batch 1 of the permission-code
// unification). Plain Dart, no build_runner, no Flutter: it READS the source
// text of the existing permission files, so the registry data is never typed
// by hand.
//
// Usage (from the repository root):
//   dart run tool/gen_perm_registry.dart                  -> regenerate data
//   dart run tool/gen_perm_registry.dart --matrix=<path to Detailed_matrix.txt>
//        -> first refresh tool/data/permission_matrix_578.tsv from the company
//           matrix, then regenerate.
//   dart run tool/gen_perm_registry.dart --csv=<path>     -> also write the
//        mapping CSV (legacy code, suggested ref, confidence, reason).
//
// Outputs (all overwritten):
//   packages/picpos_permissions/lib/src/data/permission_entries_<n>.dart
//   test/structural/perm_registry_map.snapshot.txt  (frozen 279-code map)
//
// This script changes no behaviour: it only reads lib/core/permissions/*.dart.
import 'dart:convert';
import 'dart:io';

const String _permDir = 'lib/core/permissions';
const String _matrixTsv = 'tool/data/permission_matrix_578.tsv';
const String _dataDir = 'packages/picpos_permissions/lib/src/data';
const String _snapshotFile = 'test/structural/perm_registry_map.snapshot.txt';
const int _chunk = 70;

/// Files that hold masterList rows (permission_codes.dart + its five
/// extension files).
const List<String> _entryFiles = [
  'permission_codes.dart',
  'permission_master_entries_mid.dart',
  'permission_master_entries_v201.dart',
  'fiscal_permission_codes.dart',
  'warehouse_permission_codes.dart',
  'mirror_permission_codes.dart',
];

String _read(String path) =>
    File(path).readAsStringSync(encoding: utf8).replaceAll('\r\n', '\n');

// ───────────────────────── matrix ─────────────────────────

class MatrixRow {
  MatrixRow(this.ref, this.module, this.moduleAr, this.screenAr, this.actionAr);
  final String ref;
  final String module;
  final String moduleAr;
  final String screenAr;
  final String actionAr;
  String get screen => ref.substring(0, 6);
}

void _refreshMatrix(String source) {
  final lines = _read(source).split('\n');
  final out = StringBuffer('ref\tmodule_ar\tscreen_ar\taction_ar\n');
  var moduleAr = '';
  var count = 0;
  final head = RegExp(r'^(.+?)\s*\|\s*M\d\d\s*$');
  final row = RegExp(r'^(M\d\d\.\d\d\.\d\d) \|\| (.*?) \|\| (.*?) \|\| ');
  for (final l in lines) {
    final h = head.firstMatch(l);
    if (h != null) {
      moduleAr = h.group(1)!.trim();
      continue;
    }
    final m = row.firstMatch(l);
    if (m != null) {
      out.writeln('${m.group(1)}\t$moduleAr\t${m.group(2)!.trim()}\t'
          '${m.group(3)!.trim()}');
      count++;
    }
  }
  if (count != 578) {
    stderr.writeln('matrix rows = $count (expected 578)');
    exit(2);
  }
  File(_matrixTsv)
    ..createSync(recursive: true)
    ..writeAsStringSync(out.toString(), encoding: utf8);
}

List<MatrixRow> _loadMatrix() {
  final rows = <MatrixRow>[];
  final lines = _read(_matrixTsv).split('\n');
  for (final l in lines.skip(1)) {
    if (l.trim().isEmpty) continue;
    final p = l.split('\t');
    rows.add(MatrixRow(p[0], p[0].substring(0, 3), p[1], p[2], p[3]));
  }
  return rows;
}

// ───────────────────────── sources ─────────────────────────

class Entry {
  Entry({
    required this.code,
    required this.owner,
    required this.dartName,
    required this.nameAr,
    required this.category,
    required this.inMasterList,
  });
  final String code;
  final String? owner;
  final String? dartName;
  String nameAr;
  String category;
  bool inMasterList;
  String nameEn = '';
  // Mapping result.
  String confidence = 'none';
  String suggestedRef = '';
  double score = 0;
  String reason = '';
  List<String> candidates = [];
  String key = '';
}

/// `PermissionCodes` constants that are grant-mode markers, not permissions
/// ('allow', 'conditional', 'cond:'). They are excluded from the registry.
const Set<String> _notCodes = {
  'grantAllow',
  'grantConditional',
  'conditionalPrefix',
};

String _unescape(String s) => s
    .replaceAll(r"\'", "'")
    .replaceAll(r'\$', r'$')
    .replaceAll(r'\\', r'\');

/// owner -> (dartName -> value)
Map<String, Map<String, String>> _constants() {
  final result = <String, Map<String, String>>{};
  final classRe = RegExp(r'^(?:abstract final |final )?class (\w+)',
      multiLine: true);
  final constRe = RegExp(
      r"static const (?:String )?(\w+)\s*=\s*'([^']*)'\s*;");
  for (final f in _entryFiles) {
    final text = _read('$_permDir/$f');
    final classes = classRe.allMatches(text).toList();
    for (final m in constRe.allMatches(text)) {
      String? owner;
      for (final c in classes) {
        if (c.start < m.start) owner = c.group(1);
      }
      if (owner == null) continue;
      result.putIfAbsent(owner, () => {})[m.group(1)!] = m.group(2)!;
    }
  }
  return result;
}

String _resolve(String expr, Map<String, Map<String, String>> consts,
    {String? fileOwner}) {
  expr = expr.trim();
  if (expr.startsWith("'")) return expr.substring(1, expr.length - 1);
  if (expr == 'kWarehouseMobileCategory') return 'warehouse_mobile';
  if (expr.contains('.')) {
    final p = expr.split('.');
    final v = consts[p[0]]?[p[1]];
    if (v == null) throw StateError('unresolved $expr');
    return v;
  }
  final v = consts[fileOwner ?? 'PermissionCodes']?[expr] ??
      consts['PermissionCodes']?[expr];
  if (v == null) throw StateError('unresolved $expr');
  return v;
}

({String? owner, String? dartName}) _ownerOf(
    String code, Map<String, Map<String, String>> consts) {
  for (final o in consts.entries) {
    for (final c in o.value.entries) {
      if (c.value == code) return (owner: o.key, dartName: c.key);
    }
  }
  return (owner: null, dartName: null);
}

List<Entry> _collect(Map<String, Map<String, String>> consts) {
  final entries = <Entry>[];
  final seen = <String>{};
  final rowRe = RegExp(
      r"\{\s*'code':\s*([\w.']+?)\s*,\s*'name':\s*tr\(\s*'((?:[^'\\]|\\.)*)'\s*\)\s*,\s*'category':\s*([\w.']+?)\s*,?\s*\}");
  final codeKeyRe = RegExp(r"'code':");
  for (final f in _entryFiles) {
    final text = _read('$_permDir/$f');
    final rows = rowRe.allMatches(text).toList();
    final keys = codeKeyRe.allMatches(text).length;
    if (rows.length != keys) {
      throw StateError('$f: parsed ${rows.length} rows but $keys code keys');
    }
    for (final m in rows) {
      final code = _resolve(m.group(1)!, consts);
      if (!seen.add(code)) throw StateError('duplicate masterList code $code');
      final o = _ownerOf(code, consts);
      entries.add(Entry(
        code: code,
        owner: o.owner,
        dartName: o.dartName,
        nameAr: _unescape(m.group(2)!),
        category: _resolve(m.group(3)!, consts),
        inMasterList: true,
      ));
    }
  }
  // Constants that exist in PermissionCodes but are not in masterList.
  for (final o in consts.entries) {
    if (o.key != 'PermissionCodes') continue;
    for (final c in o.value.entries) {
      // grant-mode markers living in the same class: not permission codes.
      if (_notCodes.contains(c.key)) continue;
      if (seen.add(c.value)) {
        entries.add(Entry(
          code: c.value,
          owner: o.key,
          dartName: c.key,
          nameAr: '',
          category: '',
          inMasterList: false,
        ));
      }
    }
  }
  return entries;
}

// ───────────────────────── English names ─────────────────────────

void _attachEnglish(List<Entry> entries) {
  final en = jsonDecode(File('assets/i18n/en.json').readAsStringSync(
      encoding: utf8)) as Map<String, dynamic>;
  for (final e in entries) {
    final v = en[e.nameAr];
    if (v is String && v.trim().isNotEmpty) e.nameEn = v;
  }
}

// ───────────────────────── matching ─────────────────────────

String _norm(String s) {
  var t = s
      .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp('[\u0622\u0623\u0625]'), '\u0627')
      .replaceAll('\u0629', '\u0647')
      .replaceAll('\u0649', '\u064A')
      .toLowerCase()
      .replaceAll(RegExp(r'[^\u0600-\u06FFa-z0-9 ]'), ' ');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

const _stop = {'و', 'في', 'من', 'على', 'الي', 'عن', 'او', 'مع', 'ال'};

Set<String> _tokens(String s) {
  final out = <String>{};
  for (var w in _norm(s).split(' ')) {
    if (w.isEmpty) continue;
    if (w.length > 2 && w.startsWith('ال')) w = w.substring(2);
    if (w.length > 1 && w.startsWith('و') && w.length > 3) w = w.substring(1);
    if (_stop.contains(w)) continue;
    out.add(w);
  }
  return out;
}

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

double _jaccard(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final i = a.intersection(b).length;
  return i / (a.length + b.length - i);
}

/// Modules a masterList category may plausibly belong to. Used ONLY to veto
/// a false "exact" (same words, wrong module) and to prefer candidates; it
/// never assigns a number by itself. A category absent here can never be
/// "exact".
const Map<String, Set<String>> _plausibleModules = {
  'pos': {'M09'},
  'dashboard': {'M29', 'M30'},
  'inventory': {'M02', 'M32'},
  'products': {'M01', 'M02'},
  'categories': {'M01', 'M02'},
  'customers': {'M01', 'M07', 'M08'},
  'suppliers': {'M01', 'M03'},
  'purchases': {'M03'},
  'sales': {'M07', 'M08'},
  'offers': {'M16'},
  'delivery': {'M14'},
  'tables': {'M11'},
  'kitchen': {'M12'},
  'treasury': {'M04'},
  'hr': {'M23'},
  'reports': {'M29'},
  'settings': {'M01'},
  'users': {'M01'},
  'loyalty': {'M17'},
  'einvoice': {'M28'},
  'accounting': {'M05', 'M06'},
  'manufacturing': {'M22'},
  'assets': {'M26'},
  'analytics': {'M30'},
  'branches': {'M01', 'M31'},
  'distribution': {'M24', 'M25'},
};

/// legacy code -> a matrix row with identical words in an implausible module.
final Map<String, String> _vetoed = {};

void _match(List<Entry> entries, List<MatrixRow> matrix) {
  final rowTokens = {
    for (final r in matrix) r.ref: _tokens('${r.screenAr} ${r.actionAr}'),
  };
  final actionTokens = {for (final r in matrix) r.ref: _tokens(r.actionAr)};
  final actionCount = <String, int>{};
  for (final r in matrix) {
    final k = actionTokens[r.ref]!.toList()..sort();
    actionCount.update(k.join(' '), (v) => v + 1, ifAbsent: () => 1);
  }

  for (final e in entries) {
    if (e.nameAr.isEmpty) {
      e.reason = 'no masterList name';
      continue;
    }
    final lt = _tokens(e.nameAr);
    final exact = <String>[];
    final plausible = _plausibleModules[e.category] ?? const <String>{};
    for (final r in matrix) {
      final full = rowTokens[r.ref]!;
      final act = actionTokens[r.ref]!;
      final k = (act.toList()..sort()).join(' ');
      if (_sameSet(lt, full) ||
          (act.length >= 2 && _sameSet(lt, act) && actionCount[k] == 1)) {
        if (plausible.contains(r.module)) {
          exact.add(r.ref);
        } else if (!_vetoed.containsKey(e.code)) {
          _vetoed[e.code] = r.ref;
        }
      }
    }
    if (exact.length == 1) {
      e.confidence = 'exact';
      e.suggestedRef = exact.first;
      e.score = 1;
      e.reason = 'name tokens equal matrix screen+action tokens';
      continue;
    }
    if (exact.length > 1) {
      e.confidence = 'near';
      e.suggestedRef = exact.first;
      e.candidates = exact;
      e.score = 1;
      e.reason = 'ambiguous: several matrix rows have identical tokens';
      continue;
    }
    // near: best Jaccard over screen+action tokens.
    var best = 0.0;
    final top = <String>[];
    for (final r in matrix) {
      // Small bonus for rows in a plausible module so ties resolve sensibly
      // (the result is still only a suggestion, never an assignment).
      var s = _jaccard(lt, rowTokens[r.ref]!);
      if (s > 0 && plausible.contains(r.module)) s += 0.01;
      if (s > best + 1e-9) {
        best = s;
        top
          ..clear()
          ..add(r.ref);
      } else if ((s - best).abs() <= 1e-9 && s > 0) {
        top.add(r.ref);
      }
    }
    if (best >= 0.5) {
      e.confidence = 'near';
      e.suggestedRef = top.first;
      e.candidates = top;
      e.score = best;
      e.reason = top.length > 1
          ? 'token overlap ${best.toStringAsFixed(2)}, tie between ${top.length} rows'
          : 'token overlap ${best.toStringAsFixed(2)}';
    } else {
      e.reason = best > 0
          ? 'best token overlap only ${best.toStringAsFixed(2)}'
          : 'no shared tokens';
      e.score = best;
    }
  }

  for (final e in entries) {
    final v = _vetoed[e.code];
    if (v != null && e.confidence != 'exact') {
      e.reason += '; identical words also in $v (module implausible for '
          'category ${e.category}, not auto-matched)';
    }
  }

  // Two legacy codes claiming one matrix number: neither is "exact".
  final claims = <String, List<Entry>>{};
  for (final e in entries.where((e) => e.confidence == 'exact')) {
    claims.putIfAbsent(e.suggestedRef, () => []).add(e);
  }
  for (final c in claims.entries.where((c) => c.value.length > 1)) {
    for (final e in c.value) {
      e.confidence = 'near';
      e.candidates = [c.key];
      e.reason = 'conflict: ${c.value.length} legacy codes match ${c.key}';
    }
  }

  var n = 0;
  for (final e in entries) {
    if (e.confidence == 'exact') {
      e.key = e.suggestedRef;
    } else {
      n++;
      e.key = 'UNMAPPED.$n';
    }
  }
}

// ───────────────────────── output ─────────────────────────

String _q(String s) {
  final b = StringBuffer("'");
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    switch (c) {
      case '\\':
        b.write(r'\\');
      case "'":
        b.write(r"\'");
      case r'$':
        b.write(r'\$');
      case '\n':
        b.write(r'\n');
      default:
        b.write(c);
    }
  }
  return (b..write("'")).toString();
}

String _qn(String? s) => s == null ? 'null' : _q(s);

void _writeData(List<Entry> entries, Map<String, MatrixRow> byRef) {
  final dir = Directory(_dataDir)..createSync(recursive: true);
  for (final f in dir.listSync().whereType<File>()) {
    if (f.path.contains('permission_entries_')) f.deleteSync();
  }
  final parts = <List<Entry>>[];
  for (var i = 0; i < entries.length; i += _chunk) {
    parts.add(entries.sublist(
        i, i + _chunk > entries.length ? entries.length : i + _chunk));
  }
  for (var p = 0; p < parts.length; p++) {
    final b = StringBuffer()
      ..writeln('// GENERATED by tool/gen_perm_registry.dart. Do not edit by '
          'hand; regenerate instead.')
      ..writeln("import '../permission_entry.dart';")
      ..writeln()
      ..writeln('const List<PermissionEntry> kPermissionEntriesPart${p + 1} = [');
    for (final e in parts[p]) {
      final row = e.confidence == 'exact' ? byRef[e.key] : null;
      b
        ..writeln('  PermissionEntry(')
        ..writeln('    key: ${_q(e.key)},')
        ..writeln('    legacyCode: ${_q(e.code)},')
        ..writeln('    ownerClass: ${_qn(e.owner)},')
        ..writeln('    dartName: ${_qn(e.dartName)},')
        ..writeln('    module: ${_qn(row?.module)},')
        ..writeln('    screen: ${_qn(row?.screen)},')
        ..writeln('    screenNameAr: ${_qn(row?.screenAr)},')
        ..writeln('    actionNameAr: ${_qn(row?.actionAr)},')
        ..writeln('    nameAr: ${_q(e.nameAr)},')
        ..writeln('    nameEn: ${_q(e.nameEn)},')
        ..writeln('    category: ${_q(e.category)},')
        ..writeln('    inMasterList: ${e.inMasterList},')
        ..writeln('    confidence: MappingConfidence.${e.confidence},')
        ..writeln('    suggestedRef: ${_qn(e.suggestedRef.isEmpty ? null : e.suggestedRef)},')
        ..writeln('  ),');
    }
    b.writeln('];');
    File('$_dataDir/permission_entries_${p + 1}.dart')
        .writeAsStringSync(b.toString(), encoding: utf8);
  }
  // Index file listing the parts.
  final idx = StringBuffer()
    ..writeln('// GENERATED by tool/gen_perm_registry.dart. Do not edit by hand.')
    ..writeln("import '../permission_entry.dart';");
  for (var p = 1; p <= parts.length; p++) {
    idx.writeln("import 'permission_entries_$p.dart';");
  }
  idx
    ..writeln()
    ..writeln('const List<PermissionEntry> kAllPermissionEntries = [');
  for (var p = 1; p <= parts.length; p++) {
    idx.writeln('  ...kPermissionEntriesPart$p,');
  }
  idx.writeln('];');
  File('$_dataDir/permission_entries.dart')
      .writeAsStringSync(idx.toString(), encoding: utf8);
}

void _writeSnapshot(List<Entry> entries) {
  final b = StringBuffer()
    ..writeln('# Frozen map of the legacy permission codes (279). Format:')
    ..writeln('# legacyCode|registryKey|confidence|category|inMasterList')
    ..writeln('# Regenerate with tool/gen_perm_registry.dart ONLY with an '
        'explicit decision; a diff here means the map changed.');
  for (final e in entries) {
    b.writeln(
        '${e.code}|${e.key}|${e.confidence}|${e.category}|${e.inMasterList}');
  }
  File(_snapshotFile)
      .writeAsStringSync(b.toString(), encoding: utf8);
}

String _csvCell(String s) =>
    (s.contains(',') || s.contains('"') || s.contains('\n'))
        ? '"${s.replaceAll('"', '""')}"'
        : s;

void _writeCsv(String path, List<Entry> entries, Map<String, MatrixRow> byRef) {
  final b = StringBuffer('\u{FEFF}')
    ..writeln('legacy_code,dart_name,registry_key,suggested_ref,confidence,'
        'score,name_ar,name_en,category,matrix_screen,matrix_action,'
        'other_candidates,reason');
  for (final e in entries) {
    final r = byRef[e.suggestedRef];
    final others = e.candidates.where((c) => c != e.suggestedRef).join(' ');
    b.writeln([
      e.code,
      e.dartName ?? '',
      e.key,
      e.suggestedRef,
      e.confidence,
      e.score.toStringAsFixed(2),
      e.nameAr,
      e.nameEn,
      e.category,
      r?.screenAr ?? '',
      r?.actionAr ?? '',
      others,
      e.reason,
    ].map(_csvCell).join(','));
  }
  File(path).writeAsStringSync(b.toString(), encoding: utf8);
}

void main(List<String> args) {
  String? matrixSrc;
  String? csv;
  for (final a in args) {
    if (a.startsWith('--matrix=')) matrixSrc = a.substring(9);
    if (a.startsWith('--csv=')) csv = a.substring(6);
  }
  if (matrixSrc != null) _refreshMatrix(matrixSrc);
  final matrix = _loadMatrix();
  final byRef = {for (final r in matrix) r.ref: r};
  final consts = _constants();
  final entries = _collect(consts);
  _attachEnglish(entries);
  _match(entries, matrix);
  _writeData(entries, byRef);
  _writeSnapshot(entries);
  if (csv != null) _writeCsv(csv, entries, byRef);

  final by = <String, int>{};
  for (final e in entries) {
    by.update(e.confidence, (v) => v + 1, ifAbsent: () => 1);
  }
  stdout.writeln('entries=${entries.length} '
      'inMasterList=${entries.where((e) => e.inMasterList).length} '
      'matrixRows=${matrix.length} $by '
      'missingEnglish=${entries.where((e) => e.nameEn.isEmpty).length} '
      'noOwner=${entries.where((e) => e.owner == null).length}');
}
