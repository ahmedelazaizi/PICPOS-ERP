// Static permission audit.
//
//   dart run tool/permission_audit.dart          -> writes
//   .agents/permission_audit/report.md
//
// Pure text scan of lib/ and test/ (no Flutter imports) so it runs in CI and
// can be imported by test/unit/permission_audit_invariants_test.dart.
import 'dart:io';

class CodeInfo {
  CodeInfo(this.code, this.owner, this.constName);
  final String code;
  final String owner; // defining class
  final String constName;
  String label = '';
  String category = '';
  int registrations = 0;
  final ui = <String, int>{};
  final api = <String, int>{};
  final data = <String, int>{};
  final service = <String, int>{};
  final core = <String, int>{};
  final tests = <String, int>{};
  bool inMatrix = false;
  bool inSeeder = false;
  bool nonToggleable = false;
  bool knownUnenforced = false;
  bool parityGap = false;
  bool inScreenMap = false;

  int get enforcementRefs =>
      ui.length + api.length + data.length + service.length + core.length;
  int get serverRefs => api.length + data.length + service.length;
  bool get looksMutating => RegExp(
          r'(create|edit|delete|manage|add|remove|approve|cancel|post|save|update|adjust|apply|submit|void|refund|pay|transfer|close|reopen|restore|clear|lock|pair|revoke|settle|import|backup)')
      .hasMatch(code);
}

class AuditResult {
  final codes = <String, CodeInfo>{};
  final unregisteredLiterals = <String, Set<String>>{}; // code -> files
  final duplicateRegistrations = <String>[];
  final registeredNotDefined = <String>[];
  final screensWithoutMapping = <String>[];
  final nonToggleableNotRegistered = <String>[];
  final nonToggleableButEnforced = <String>[];
  final nonToggleableWithoutReason = <String>[];
  final familyDivergence = <String>[];
  final nonToggleableGrantedToRoles = <String>[];
  final matrixOnly = <String>[];
  final noDefaultRole = <String>[];
  int filesScanned = 0;

  List<CodeInfo> get dead => [
        for (final c in codes.values)
          if (c.enforcementRefs == 0 && !c.nonToggleable && !c.knownUnenforced) c
      ];
  List<CodeInfo> get uiOnlyMutating => [
        for (final c in codes.values)
          if (c.ui.isNotEmpty && c.serverRefs == 0 && c.looksMutating) c
      ];
}

String _norm(String p) => p.replaceAll('\\', '/');

String _stripComments(String s) =>
    s.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');

String? _layer(String rel) {
  if (rel.startsWith('test/')) return 'test';
  if (rel.startsWith('lib/services/api/') ||
      rel.startsWith('lib/web/') ||
      rel.contains('/api_')) {
    return 'api';
  }
  if (rel.startsWith('lib/data/')) return 'data';
  if (rel.startsWith('lib/services/')) return 'service';
  if (rel.startsWith('lib/presentation/')) return 'ui';
  if (rel.startsWith('lib/core/')) return 'core';
  return 'core';
}

bool _isDefinition(String rel) =>
    rel.startsWith('lib/core/permissions/permission_codes.dart') ||
    rel.startsWith('lib/core/permissions/permission_master_entries') ||
    rel.endsWith('role_grant_matrix.dart') ||
    rel.endsWith('permission_enforcement_registry.dart') ||
    rel.endsWith('permission_categories.dart') ||
    rel.endsWith('web_table_policy.dart') ||
    rel.endsWith('permission_retired_codes.dart') ||
    rel.endsWith('screen_access_resolver.dart') ||
    rel.contains('lib/data/database/database_seeder') ||
    RegExp(r'lib/core/permissions/\w*permission_codes\.dart').hasMatch(rel);

AuditResult runAudit([String root = '.']) {
  final r = AuditResult();
  final files = <String, String>{};
  for (final dir in ['lib', 'test']) {
    final d = Directory('$root/$dir');
    if (!d.existsSync()) continue;
    for (final f in d.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      var rel = _norm(f.path);
      if (rel.startsWith('$root/')) rel = rel.substring(root.length + 1);
      if (rel.endsWith('.g.dart')) continue;
      files[rel] = f.readAsStringSync();
    }
  }
  r.filesScanned = files.length;

  // 1. definitions: every `static const [String] x = 'code';` in the
  // permission code files, attributed to the nearest enclosing class.
  final byOwnerConst = <String, CodeInfo>{};
  final defRe = RegExp(
      r"static const (?:String )?(\w+)\s*=\s*'([a-z][a-z0-9_]*)';");
  final classRe = RegExp(r'class (\w+)');
  for (final e in files.entries) {
    if (!RegExp(r'lib/core/permissions/\w*permission_codes\.dart$')
        .hasMatch(e.key)) {
      continue;
    }
    final src = e.value;
    final classes = classRe.allMatches(src).toList();
    for (final m in defRe.allMatches(src)) {
      var owner = 'PermissionCodes';
      for (final c in classes) {
        if (c.start < m.start) owner = c.group(1)!;
      }
      if (!m.group(2)!.contains('_')) continue; // mode constants, not codes
      final info = CodeInfo(m.group(2)!, owner, m.group(1)!);
      if (r.codes.containsKey(info.code)) continue;
      r.codes[info.code] = info;
      byOwnerConst['$owner.${info.constName}'] = info;
    }
  }
  CodeInfo? resolve(String? owner, String name) =>
      byOwnerConst['${owner ?? 'PermissionCodes'}.$name'];

  // Perm.x (package picpos_permissions) is the second reference form a
  // hand-kept registry file may use (batch 3b: a file near its size ceiling).
  final permByName = <String, String>{};
  final permFile = File('$root/packages/picpos_permissions/lib/src/perm.dart');
  if (permFile.existsSync()) {
    for (final m in RegExp(r"static const String (\w+) = '([a-z][a-z0-9_]*)';")
        .allMatches(permFile.readAsStringSync())) {
      permByName[m.group(1)!] = m.group(2)!;
    }
  }
  String? refToCode(String owner, String name) =>
      owner == 'Perm' ? permByName[name] : resolve(owner, name)?.code;

  // 2. registrations in masterList (+ fragments / other entry lists).
  final entryRe = RegExp(
      r"'code':\s*(?:(\w+)\s*\.\s*)?(\w+)\s*,\s*'name':\s*tr\('((?:[^'\\]|\\.)*)'\)\s*,\s*'category':\s*([^,}\s]+)");
  for (final e in files.entries) {
    if (!e.key.startsWith('lib/core/permissions/')) continue;
    for (final m in entryRe.allMatches(e.value)) {
      final info = resolve(m.group(1), m.group(2)!) ??
          // bare name inside a sibling class
          r.codes.values.where((c) => c.constName == m.group(2)).firstOrNull;
      if (info == null) {
        r.registeredNotDefined.add('${m.group(1) ?? ''}.${m.group(2)}');
        continue;
      }
      info.registrations++;
      info.label = m.group(3)!;
      info.category = m.group(4)!.replaceAll("'", '');
    }
  }
  for (final c in r.codes.values) {
    if (c.registrations > 1) r.duplicateRegistrations.add(c.code);
  }

  // 3. registry sets.
  Set<String> keysOf(String file, String anchor, {bool mapKeys = false}) {
    final src = _stripComments(files[file] ?? '');
    final s = src.indexOf(anchor);
    if (s < 0) return {};
    final e = src.indexOf(RegExp(r'\n  \};'), s);
    final body = src.substring(s, e < 0 ? src.length : e);
    return {
      for (final m in RegExp(mapKeys ? r"'([a-z0-9_]+)'\s*:" : r"^\s*'([a-z0-9_]+)',",
              multiLine: true)
          .allMatches(body))
        m.group(1)!,
      // a code written as a constant reference (PermissionCodes.x / Perm.x)
      if (!mapKeys)
        for (final m in RegExp(r'^\s*(\w+)\s*\.\s*(\w+),', multiLine: true)
            .allMatches(body))
          ?refToCode(m.group(1)!, m.group(2)!),
    };
  }

  final nonTog = keysOf(
      'lib/core/permissions/permission_codes.dart', 'nonToggleable =>',
      mapKeys: true);
  final known = keysOf('lib/core/permissions/permission_enforcement_registry.dart',
      'knownUnenforced = {');
  // الحجوزات المتقاعدة (قرار المالك 2026-11): سجلٌّ في ملفٍّ مستقل ينتشر في known.
  known.addAll(keysOf('lib/core/permissions/permission_retired_codes.dart',
      'kRetiredBookingsPermissionCodes = {'));
  final gaps = keysOf('lib/core/permissions/permission_enforcement_registry.dart',
      'picposParityGaps = {');
  for (final c in r.codes.values) {
    c.nonToggleable = nonTog.contains(c.code);
    c.knownUnenforced = known.contains(c.code);
    c.parityGap = gaps.contains(c.code);
  }
  for (final k in nonTog) {
    if (!r.codes.containsKey(k)) r.nonToggleableNotRegistered.add(k);
  }

  // 4. references.
  final classNames = r.codes.values.map((c) => c.owner).toSet();
  final constRe = RegExp('\\b(${classNames.join('|')})\\s*\\.\\s*(\\w+)');
  final literalRe = RegExp(r"""['"]([a-z][a-z0-9]*(?:_[a-z0-9]+)+)['"]""");
  final permCtxRe = RegExp(
      r"""(?:permission\w*\s*:|requirePermission\([^;]*?,|hasPermission\(|userHasPermission\(|requireAnyPermission\([^;]*?\[)\s*['"]([a-z][a-z0-9_]+)['"]""");
  Set<String> codesIn(String src) {
    final out = <String>{};
    for (final m in constRe.allMatches(src)) {
      final c = resolve(m.group(1), m.group(2)!);
      if (c != null) out.add(c.code);
    }
    for (final m in literalRe.allMatches(src)) {
      if (r.codes.containsKey(m.group(1))) out.add(m.group(1)!);
    }
    for (final m in RegExp(r'\bPerm\s*\.\s*(\w+)').allMatches(src)) {
      final code = permByName[m.group(1)];
      if (code != null && r.codes.containsKey(code)) out.add(code);
    }
    return out;
  }

  final matrixCodes = <String>{};
  final seederCodes = <String>{};
  for (final e in files.entries) {
    final rel = e.key;
    final src = _stripComments(e.value);
    if (rel.endsWith('role_grant_matrix.dart')) {
      matrixCodes.addAll(codesIn(src));
      continue;
    }
    if (rel.contains('lib/data/database/database_seeder_permissions')) {
      seederCodes.addAll(codesIn(src));
      continue;
    }
    if (rel.contains('lib/data/database/database_seeder')) continue;
    if (_isDefinition(rel)) {
      continue;
    }
    final layer = _layer(rel)!;
    for (final code in codesIn(src)) {
      final c = r.codes[code]!;
      final map = switch (layer) {
        'ui' => c.ui,
        'api' => c.api,
        'data' => c.data,
        'service' => c.service,
        'test' => c.tests,
        _ => c.core,
      };
      map[rel] = (map[rel] ?? 0) + 1;
    }
    // referenced-but-unregistered literals in permission call contexts.
    if (layer != 'test') {
      for (final m in permCtxRe.allMatches(src)) {
        final lit = m.group(1)!;
        if (!r.codes.containsKey(lit)) {
          r.unregisteredLiterals.putIfAbsent(lit, () => {}).add(rel);
        }
      }
    }
  }
  for (final c in r.codes.values) {
    c.inMatrix = matrixCodes.contains(c.code);
    c.inSeeder = seederCodes.contains(c.code);
    if (c.registrations == 0) r.registeredNotDefined.add('NOT-REGISTERED:${c.code}');
    if (c.nonToggleable && c.enforcementRefs > 0) {
      r.nonToggleableButEnforced.add(c.code);
    }
    if (c.nonToggleable && (c.inMatrix || c.inSeeder)) {
      r.nonToggleableGrantedToRoles.add(c.code);
    }
    if (c.inMatrix && !c.inSeeder) r.matrixOnly.add(c.code);
    if (!c.inMatrix && !c.inSeeder && !c.nonToggleable) r.noDefaultRole.add(c.code);
  }

  // 5. screens without permission mapping.
  final auth = files['lib/data/providers/auth_providers.dart'] ?? '';
  final mapStart = auth.indexOf('const screenPermissionMap');
  final mapEnd = mapStart < 0 ? -1 : auth.indexOf('};', mapStart);
  final mapped = mapStart < 0
      ? <String>{}
      : {
          for (final m in RegExp(r'ScreenId\.(\w+)\s*:')
              .allMatches(auth.substring(mapStart, mapEnd)))
            m.group(1)!
        };
  mapped.addAll({
    for (final m in RegExp(r'^\s*ScreenId\.(\w+)\s*:', multiLine: true)
        .allMatches(files['lib/core/permissions/screen_access_resolver.dart'] ?? ''))
      m.group(1)!
  });
  for (final e in files.entries) {
    final m = RegExp(r'enum ScreenId\s*\{([^}]*)\}').firstMatch(e.value);
    if (m == null) continue;
    final ids = RegExp(r'^\s*(\w+)\s*[,;(]', multiLine: true)
        .allMatches(_stripComments(m.group(1)!))
        .map((x) => x.group(1)!);
    for (final id in ids) {
      if (const {'for', 'if', 'final', 'static', 'const'}.contains(id)) continue;
      if (!mapped.contains(id)) r.screensWithoutMapping.add(id);
    }
    break;
  }

  // 6. family divergence: same prefix guarded in UI by one code and on the
  // server by another (both mutating) -> candidates for "same action, two codes".
  final fam = <String, List<CodeInfo>>{};
  for (final c in r.codes.values) {
    final t = c.code.split('_');
    fam.putIfAbsent(t.length > 1 ? '${t[0]}_${t[1]}' : t[0], () => []).add(c);
    }
  for (final e in fam.entries) {
    final uiOnly = [
      for (final c in e.value)
        if (c.ui.isNotEmpty && c.serverRefs == 0 && c.looksMutating) c.code
    ];
    final apiOnly = [
      for (final c in e.value)
        if (c.serverRefs > 0 && c.ui.isEmpty && c.looksMutating) c.code
    ];
    if (uiOnly.isNotEmpty && apiOnly.isNotEmpty) {
      r.familyDivergence.add(
          '${e.key}: UI-only {${uiOnly.join(', ')}} vs server-only {${apiOnly.join(', ')}}');
    }
  }
  return r;
}

String renderReport(AuditResult r) {
  final b = StringBuffer();
  final all = r.codes.values.toList()..sort((a, b) => a.code.compareTo(b.code));
  String files(Map<String, int> m) => m.isEmpty
      ? '-'
      : (m.keys.take(3).map((k) => k.split('/').last).join(', ') +
          (m.length > 3 ? ' +${m.length - 3}' : ''));
  b.writeln('# Permission audit report');
  b.writeln();
  b.writeln('Generated by `dart run tool/permission_audit.dart` '
      '(${r.filesScanned} files scanned). Do not hand-edit.');
  b.writeln();
  b.writeln('## Summary');
  b.writeln();
  b.writeln('- codes defined: ${all.length}');
  b.writeln('- registered (masterList/entries): '
      '${all.where((c) => c.registrations == 1).length}; '
      'duplicates: ${r.duplicateRegistrations.length}; '
      'defined but not registered: '
      '${all.where((c) => c.registrations == 0).length}');
  b.writeln('- with UI gate: ${all.where((c) => c.ui.isNotEmpty).length}; '
      'with server/data/service gate: ${all.where((c) => c.serverRefs > 0).length}; '
      'with test reference: ${all.where((c) => c.tests.isNotEmpty).length}');
  b.writeln('- (i) dead / unenforced: ${r.dead.length}');
  b.writeln('- (ii) literals used as permission but not registered: '
      '${r.unregisteredLiterals.length}');
  b.writeln('- (iii) UI-gated only, mutating-looking: ${r.uiOnlyMutating.length}');
  b.writeln('- (iv) ScreenId without screenPermissionMap entry: '
      '${r.screensWithoutMapping.length}');
  b.writeln('- (v) toggle mismatches: nonToggleable-but-enforced '
      '${r.nonToggleableButEnforced.length}, nonToggleable-but-granted '
      '${r.nonToggleableGrantedToRoles.length}, nonToggleable-not-registered '
      '${r.nonToggleableNotRegistered.length}');
  b.writeln('- (vi) family divergences: ${r.familyDivergence.length}');
  b.writeln('- registered, never granted to any default role '
      '(admin catch-all only): ${r.noDefaultRole.length}');
  b.writeln();

  void section(String title, Iterable<String> lines) {
    b.writeln('## $title');
    b.writeln();
    if (lines.isEmpty) {
      b.writeln('_none_');
    } else {
      for (final l in lines) {
        b.writeln('- $l');
      }
    }
    b.writeln();
  }

  section('(i) Dead / unenforced codes (الصلاحيات المعطلة)', [
    for (final c in r.dead)
      '`${c.code}` — ${c.label} (category ${c.category})',
    for (final c in all.where((c) => c.knownUnenforced))
      '`${c.code}` — registered in knownUnenforced (tracked)',
  ]);
  section('(ii) Referenced as permission but not registered', [
    for (final e in r.unregisteredLiterals.entries)
      '`${e.key}` in ${e.value.take(3).join(', ')}',
    ...r.registeredNotDefined,
    ...r.duplicateRegistrations.map((c) => 'duplicate registration: `$c`'),
  ]);
  section('(iii) UI-gated only (no API/data/service reference), mutating-looking', [
    for (final c in r.uiOnlyMutating) '`${c.code}` — UI: ${files(c.ui)}',
  ]);
  section(
      '(iv) ScreenId in neither screenPermissionMap nor screen_access_resolver '
      '(may still be gated by NavItemDef.permission or an in-screen guard)',
      r.screensWithoutMapping);
  section('(v) Toggle / grant mismatches', [
    for (final c in r.nonToggleableButEnforced)
      '`$c` is nonToggleable but has enforcement refs (checkbox hidden, gate live)',
    for (final c in r.nonToggleableGrantedToRoles)
      '`$c` is nonToggleable but appears in a default grant list',
    for (final c in r.nonToggleableNotRegistered)
      '`$c` is in nonToggleable but not defined/registered',
    for (final c in r.matrixOnly)
      '`$c` is in RoleGrantMatrix but not in the seeder grant lists',
  ]);
  section('(vi) Same feature family: UI and server use different codes',
      r.familyDivergence);
  section('Registered but granted to no default role (admin catch-all only)', [
    for (final c in r.noDefaultRole) '`$c`',
  ]);

  b.writeln('## Per-code table');
  b.writeln();
  b.writeln(
      '| code | category | UI refs | UI files | API | data/service | tests | matrix | seeder | flags |');
  b.writeln('|---|---|---|---|---|---|---|---|---|---|');
  for (final c in all) {
    final flags = [
      if (c.enforcementRefs == 0 && !c.nonToggleable && !c.knownUnenforced) 'DEAD',
      if (c.knownUnenforced) 'known-unenforced',
      if (c.nonToggleable) 'nonToggleable',
      if (c.parityGap) 'parity-gap',
      if (c.ui.isNotEmpty && c.serverRefs == 0 && c.looksMutating) 'UI-only',
      if (c.registrations != 1) 'reg=${c.registrations}',
    ].join(' ');
    b.writeln('| `${c.code}` | ${c.category} | ${c.ui.length} | ${files(c.ui)} '
        '| ${c.api.length} | ${c.data.length + c.service.length} '
        '| ${c.tests.length} | ${c.inMatrix ? 'Y' : ''} | ${c.inSeeder ? 'Y' : ''} | $flags |');
  }
  return b.toString();
}

void main(List<String> args) {
  final r = runAudit();
  final out = File('.agents/permission_audit/report.md');
  out.parent.createSync(recursive: true);
  out.writeAsStringSync(renderReport(r));
  stdout.writeln('wrote ${out.path}: ${r.codes.length} codes, '
      'dead=${r.dead.length}, uiOnly=${r.uiOnlyMutating.length}, '
      'unregistered=${r.unregisteredLiterals.length}');
}
