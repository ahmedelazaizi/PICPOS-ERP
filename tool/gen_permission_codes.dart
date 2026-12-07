// Generator for the permission-code files (batch 2 of the unification).
//
// The registry (packages/picpos_permissions) is the source; this tool writes
//   lib/core/permissions/permission_codes.dart
//   lib/core/permissions/permission_master_entries_mid.dart
//   packages/picpos_permissions/lib/src/perm.dart   (the `Perm` constants)
// from it. Plain Dart, no build_runner. Run from the repository root:
//
//   dart run tool/gen_permission_codes.dart            -> write the files
//   dart run tool/gen_permission_codes.dart --check    -> exit 1 if they differ
//
// Values are the legacy codes, verbatim: this tool never renames a code.
import 'dart:io';

import 'package:picpos_permissions/picpos_permissions.dart';

const String kPermissionCodesPath =
    'lib/core/permissions/permission_codes.dart';
const String kMasterMidPath =
    'lib/core/permissions/permission_master_entries_mid.dart';

const String _header = '''
// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: packages/picpos_permissions (lib/src/data/*.dart).
// Regenerate with: dart run tool/gen_permission_codes.dart
// Adding a permission: docs/permissions/ADDING_A_PERMISSION.md
''';

/// `Perm`: the read-only constants for projects that cannot import `lib/`
/// (cloud server, phone apps, picpos_api_client, tool/).
const String kPermPath = 'packages/picpos_permissions/lib/src/perm.dart';

/// Every generated file: repository-relative path -> content (LF endings).
Map<String, String> buildGeneratedFiles() => {
  kPermissionCodesPath: _permissionCodes(),
  kMasterMidPath: _masterMid(),
  kPermPath: _perm(),
};

/// The `Perm` member name: the registry [PermissionEntry.dartName] when the
/// entry has one, else the legacy code in lowerCamelCase.
String _permName(PermissionEntry e) {
  if (e.dartName != null) return e.dartName!;
  final parts = e.legacyCode.split('_');
  return parts.first +
      parts.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join();
}

String _perm() {
  final names = <String, String>{};
  final b = StringBuffer(_header)
    ..writeln('''
//
// `Perm.x` is the same text as `PermissionCodes.x` (legacy values, verbatim),
// for code that cannot import the root app: the cloud server, the phone apps,
// picpos_api_client and tool/. Inside lib/ prefer `PermissionCodes.x`.

abstract final class Perm {
  Perm._();''');
  for (final e in PermissionRegistry.masterOrdered) {
    final name = _permName(e);
    final prev = names[name];
    if (prev != null) {
      throw StateError('Perm.$name collides: $prev and ${e.legacyCode}');
    }
    names[name] = e.legacyCode;
    b.writeln();
    b.writeln('  static const String $name = ${_q(e.legacyCode)};');
  }
  b.writeln('}');
  return b.toString();
}

String _q(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$').replaceAll('\n', r'\n')}'";

bool _isConst(PermissionEntry e) =>
    e.ownerClass == 'PermissionCodes' && e.dartName != null;

/// Always ONE line, even past 80 columns: the structural tests and
/// tool/permission_audit.dart read this file with a single-line regex
/// (`static const String name = 'code';`), and a wrapped constant would drop
/// out of their name -> code map (measured: baseline test fails for
/// settings_zero_cost_policy_edit). This is the one place the output is not
/// `dart format`-clean on purpose.
///
/// Preserved quirk: `salesInvoiceCorrectPayment` has always been wrapped, so
/// those scanners never saw it. Un-wrapping it makes
/// `permission_enforcement_coverage_test` call its `knownUnenforced` entry
/// stale (measured), and neither that test nor `knownUnenforced` may change in
/// batch 2. Drop [_wrappedConstants] when `knownUnenforced` moves into the
/// registry.
String _constLine(PermissionEntry e) {
  final one = '  static const String ${e.dartName} = ${_q(e.legacyCode)};';
  if (!_wrappedConstants.contains(e.dartName)) return one;
  return '  static const String ${e.dartName} =\n      ${_q(e.legacyCode)};';
}

const Set<String> _wrappedConstants = {'salesInvoiceCorrectPayment'};

String _codeExpr(PermissionEntry e, {required bool insideClass}) {
  if (e.ownerClass == null || e.dartName == null) return _q(e.legacyCode);
  if (e.ownerClass == 'PermissionCodes') {
    return insideClass ? e.dartName! : 'PermissionCodes.${e.dartName}';
  }
  return '${e.ownerClass}.${e.dartName}';
}

String _categoryExpr(PermissionEntry e) =>
    (e.masterSegment == 'warehouse' || e.masterSegment == 'mirror')
    ? 'kWarehouseMobileCategory'
    : _q(e.category);

String _masterRow(PermissionEntry e, {required bool insideClass}) {
  final code = _codeExpr(e, insideClass: insideClass);
  final name = 'tr(${_q(e.nameAr)})';
  final cat = _categoryExpr(e);
  final i1 = insideClass ? '    ' : '  ';
  final i2 = '$i1  ';
  final one = "$i1{'code': $code, 'name': $name, 'category': $cat},";
  if (one.length <= 80) return one;
  return "$i1{\n$i2'code': $code,\n$i2'name': $name,\n$i2'category': $cat,\n$i1},";
}

String _permissionCodes() {
  final master = PermissionRegistry.masterOrdered;
  final b = StringBuffer(_header)
    ..writeln('''
import 'package:picpos_erp/core/i18n/tr.dart';
import 'mirror_permission_codes.dart';
import 'warehouse_permission_codes.dart';
import 'fiscal_permission_codes.dart';
import 'permission_master_entries_mid.dart';

// Permission Codes Registry
//
// Contains all permission codes used throughout the application.
// These codes are stored in the database and checked against user roles.

class PermissionCodes {
  PermissionCodes._();''');
  for (final e in master.where(_isConst)) {
    b.writeln();
    if (e.doc != null) {
      for (final l in e.doc!.split('\n')) {
        b.writeln(l.isEmpty ? '  ///' : '  /// $l');
      }
    }
    b.writeln(_constLine(e));
  }
  b.write(_grantModeBlock);
  b.writeln();
  b.writeln('''
  /// Critical financial operations that bypass NO role: even the admin must
  /// have the explicit permission assigned.
  static const Set<String> criticalFinancialOps = {''');
  for (final e in PermissionRegistry.criticalOrdered) {
    if (!_isConst(e)) {
      throw StateError(
        'critical entry without a PermissionCodes constant: '
        '${e.legacyCode}',
      );
    }
    b.writeln('    ${e.dartName},');
  }
  b.writeln('  };');
  b.writeln();
  b.write(_nonToggleableDoc);
  b.writeln('  static Map<String, String> get nonToggleable => {');
  for (final e in PermissionRegistry.nonToggleableOrdered) {
    final one = '    ${_q(e.legacyCode)}: tr(${_q(e.nonToggleableReason!)}),';
    if (one.length <= 80) {
      b.writeln(one);
    } else {
      b.writeln('    ${_q(e.legacyCode)}: tr(');
      b.writeln('      ${_q(e.nonToggleableReason!)},');
      b.writeln('    ),');
    }
  }
  b.writeln('  };');
  b.writeln();
  b.writeln('''
  // ═══════════════════════════════════════════════════════════════════════════
  // MASTER PERMISSION LIST (Single Source of Truth for Runtime Sync)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Complete master list of ALL permissions with their codes, names, and categories.
  /// Used by `syncAllPermissions()` to ensure full DB coverage at app startup.
  static List<Map<String, String>> get masterList => [''');
  var i = 0;
  while (i < master.length) {
    if (master[i].masterSegment == 'mid') {
      while (i < master.length && master[i].masterSegment == 'mid') {
        i++;
      }
      b.writeln('    ...einvoicingToNavigationPermissionEntries,');
      continue;
    }
    b.writeln(_masterRow(master[i], insideClass: true));
    i++;
  }
  b.writeln('  ];');
  b.writeln();
  b.writeln('  /// All category names in Arabic');
  b.writeln('  static Map<String, String> get categoryNames => {');
  for (final e in PermissionRegistry.categoryNames.entries) {
    b.writeln('    ${_q(e.key)}: tr(${_q(e.value)}),');
  }
  b.writeln('  };');
  b.writeln('}');
  return b.toString();
}

String _masterMid() {
  final b = StringBuffer(_header)
    ..writeln('''
//
// Master-list entries (E-Invoicing .. Navigation & Sidebar), spread into
// PermissionCodes.masterList at the same position (order preserved).
import 'package:picpos_erp/core/i18n/tr.dart';
import 'permission_codes.dart';

List<Map<String, String>> get einvoicingToNavigationPermissionEntries => [''');
  for (final e in PermissionRegistry.masterOrdered.where(
    (e) => e.masterSegment == 'mid',
  )) {
    b.writeln(_masterRow(e, insideClass: false));
  }
  b.writeln('];');
  return b.toString();
}

const String _grantModeBlock = r'''

  // ── نمطُ منح الصلاحية ───────────────────────────────────────────────────

  /// منحٌ بلا شرط — الافتراض.
  static const String grantAllow = 'allow';

  /// منحٌ **مشروط**: الصلاحيةُ ممنوحةٌ ويمرّ تنفيذُها بموافقة مسؤولٍ في كلّ
  /// مرّة. عمودُها `role_permissions.grant_mode` (‏هجرة v163).
  static const String grantConditional = 'conditional';

  /// بادئةُ علامةِ «مشروط» داخلَ قائمة أكواد المستخدم.
  ///
  /// ═══ لماذا علامةٌ في نفس القائمة لا مزوِّدٌ ثانٍ ═══
  ///
  /// `currentUserPermissionsProvider` يُبطَل في مواضعَ كثيرةٍ متفرّقة — بعد
  /// كلّ حفظِ فاتورةٍ وكلّ تعديلِ صلاحيةٍ وكلّ تبديلِ دور. ومزوِّدٌ ثانٍ
  /// للمشروطة يعني موضعَ إبطالٍ ثانياً في **كلٍّ** منها؛ يُنسى واحدٌ فتبقى
  /// القائمةُ المشروطةُ بائدةً بينما الأكوادُ محدَّثة — أي صلاحيةٌ مشروطةٌ
  /// تُنفَّذ بلا موافقة. والعلامةُ في نفس القائمة تجعلها تحميلاً واحداً
  /// وإبطالاً واحداً، فلا موضعَ يُنسى أصلاً.
  ///
  /// والسابقةُ قائمةٌ في هذا الكود: القائمةُ تحمل `'system_admin'` علامةً
  /// اصطناعيّةً لا كودَ صلاحية.
  ///
  /// ⚠️ **ومقيسٌ أنّ ذلك مأمون**: لا مستهلكَ واحدٌ في `lib/` يمرّ على القائمة
  /// (`.map`/`.length`/`for`) — كلُّهم `.contains`. فمن يُضيف مستهلكاً يعدّ
  /// عناصرَها عليه أن يرشّح هذه البادئة.
  static const String conditionalPrefix = 'cond:';

  /// علامةُ الكود المشروط كما تُوضَع في قائمة أكواد المستخدم.
  static String conditionalMarker(String code) => '$conditionalPrefix$code';

  /// هل [code] ممنوحٌ **مشروطاً** لهذا المستخدم؟
  static bool isConditionalIn(List<String> codes, String code) =>
      codes.contains('$conditionalPrefix$code');
''';

const String _nonToggleableDoc = r'''
  // ═══════════════════════════════════════════════════════════════════════════
  // NON-TOGGLEABLE CODES (أكواد مالهاش إنفاذ ممكن)
  // ═══════════════════════════════════════════════════════════════════════════

  /// أكواد **مستحيل يتحلّوا بإضافة إنفاذ**. السبب واحد من التلاتة:
  ///  • الفعل موجود فعلاً بس محمي بكود/آلية تانية (تكرار اسمي، مش ثغرة).
  ///  • الفعل ده أصلاً مش موجود في الكود — الميزة ما اتبنتش.
  ///  • الفعل موجود كأثر جانبي داخلي جوه عملية تانية، مش حاجة المستخدم
  ///    بيضغط عليها بنفسه.
  ///
  /// المصفوفة دي بتوثّق سبب كل كود، و`PermissionsManagementWidget` بيستخدمها
  /// عشان يخفيهم افتراضياً من قائمة التبديل بدل ما يكدب على اللي بيستخدم
  /// الشاشة.
  ///
  /// ممنوع حذف كود من هنا من غير ما يتنقل لإنفاذ حقيقي أو لـ`knownUnenforced`
  /// الأول — اختبار ثبات المجموعتين بيتأكد إن مفيش كود يقع بين الاتنين
  /// (`permission_nontoggleable_registry_test.dart`).
  ///
  /// المصدر: حقلا `nonToggleableReason`/`nonToggleableOrder` في السجل المركزي.
''';

void main(List<String> args) {
  final check = args.contains('--check');
  var drift = 0;
  for (final e in buildGeneratedFiles().entries) {
    final f = File(e.key);
    final current = f.existsSync()
        ? f.readAsStringSync().replaceAll('\r\n', '\n')
        : null;
    if (current == e.value) continue;
    drift++;
    if (check) {
      stderr.writeln('OUT OF DATE: ${e.key}');
    } else {
      f.writeAsStringSync(e.value);
      stdout.writeln('wrote ${e.key}');
    }
  }
  if (check && drift > 0) exit(1);
  if (!check && drift == 0) stdout.writeln('already up to date');
}
