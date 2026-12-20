// Thin, UI-free layer over the existing, tested issuer
// (tool/license/issue_license_support.dart -> runIssueLicense). It validates the
// form values, calls the SAME function the command line tool uses (no signing
// logic lives here) and turns its exit codes into plain Arabic messages.
//
// Security rules kept here:
//  - the private key file is read only inside runIssueLicense, at the moment of
//    issuing; its content never reaches this layer, a log or a message;
//  - nothing is logged: the issuer's stderr lines are dropped;
//  - the licence is handed back only if its ledger row already exists when the
//    issuer emits it (ledger first, key second).

import 'dart:io';

import 'package:picpos_erp/core/edition/license_issue_args.dart';

// The tool's own sources are outside lib/, so they are imported by path.
// ignore: avoid_relative_lib_imports
import '../../../../tool/license/fy_issuer_support.dart' show isInsideGitTree;
// ignore: avoid_relative_lib_imports
import '../../../../tool/license/issue_license_support.dart';

export 'package:picpos_erp/core/edition/license_issue_args.dart' show IssueArgs;

/// Maximum tags / reference length mirror lib/core/edition/license_claims.dart.
const int kMaxModules = 64;
const int kMaxReferenceLength = 64;

/// Same pattern as `_moduleId` in lib/core/edition/license_claims.dart.
final RegExp moduleTagPattern = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

final RegExp _machineIdPattern = RegExp(r'^[0-9A-F]{16}$');

/// Strips spaces and dashes and upper-cases (what the field does while typing).
String normalizeMachineId(String raw) =>
    raw.replaceAll(RegExp(r'[\s\-]'), '').toUpperCase();

/// True when [raw] normalises to exactly 16 hexadecimal characters.
bool isValidMachineId(String raw) {
  return _machineIdPattern.hasMatch(normalizeMachineId(raw));
}

bool isValidModuleTag(String tag) => moduleTagPattern.hasMatch(tag);

bool isValidReference(String reference) {
  final r = reference.trim();
  return r.isNotEmpty &&
      r.length <= kMaxReferenceLength &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(r);
}

/// Whether [path] is inside a git working tree (same function as the CLI).
bool isLedgerPathInsideRepo(String path) => isInsideGitTree(path);

/// The ledger file used for [keyPath] / [override] (same rule as the CLI).
String effectiveLedgerPath(String keyPath, {String? override}) =>
    issuedLicensesLedgerPath(
      keyPath,
      override: (override == null || override.trim().isEmpty)
          ? null
          : override.trim(),
    );

enum IssueEdition {
  lite('lite', 'لايت'),
  full('full', 'كامل');

  const IssueEdition(this.wire, this.arabic);
  final String wire;
  final String arabic;

  static String arabicOf(String wire) {
    for (final e in values) {
      if (e.wire == wire) return e.arabic;
    }
    return wire;
  }
}

enum IssueFailure {
  noKeyPath,
  keyMissing,
  keyCorrupt,
  badMachineId,
  badModule,
  badReference,
  badInput,
  ledgerInsideRepo,
  ledgerWriteFailed,
  unexpected,
}

const Map<IssueFailure, String> _messages = {
  IssueFailure.noKeyPath:
      'لم يُحدَّد ملف المفتاح الخاص. افتح تبويب «الإعدادات» وحدّد مساره.',
  IssueFailure.keyMissing:
      'ملف المفتاح الخاص غير موجود أو لا يمكن فتحه. راجع المسار في «الإعدادات».',
  IssueFailure.keyCorrupt:
      'ملف المفتاح الخاص تالف أو ليس مفتاحاً صحيحاً. لم يُصدَر أي ترخيص.',
  IssueFailure.badMachineId:
      'رقم الجهاز غير صحيح: يجب أن يتكوّن من 16 خانة سداسية عشرية.',
  IssueFailure.badModule:
      'وحدة إضافية غير صالحة: تبدأ بحرف إنجليزي صغير ثم حروف صغيرة أو أرقام '
      'أو «_» (حتى 32 خانة) دون تكرار.',
  IssueFailure.badReference:
      'اسم العميل أو مرجع العقد مطلوب (حتى 64 حرفاً وبلا أسطر أو رموز تحكم).',
  IssueFailure.badInput: 'بيانات الإصدار غير صالحة.',
  IssueFailure.ledgerInsideRepo:
      'مسار سجل التراخيص داخل مستودع git. السجل يُحفظ خارج أي مستودع فقط؛ '
      'غيّر مساره من «الإعدادات». لم يُصدَر أي ترخيص.',
  IssueFailure.ledgerWriteFailed:
      'تعذّرت كتابة سجل التراخيص، لذلك لم يُصدَر أي مفتاح. راجع مسار السجل '
      'وصلاحيات الكتابة.',
  IssueFailure.unexpected: 'تعذّر إصدار الترخيص لسبب غير متوقع. لم يُصدَر أي مفتاح.',
};

String messageFor(IssueFailure failure) => _messages[failure]!;

class IssueRequest {
  const IssueRequest({
    required this.privateKeyPath,
    required this.machineId,
    required this.edition,
    required this.reference,
    this.modules = const [],
    this.ledgerPath,
  });

  final String privateKeyPath;
  final String machineId;
  final IssueEdition? edition;
  final String reference;
  final List<String> modules;
  final String? ledgerPath;
}

class IssueOutcome {
  const IssueOutcome.success(String this.license)
      : failure = null,
        fingerprint = null;
  const IssueOutcome.failed(IssueFailure this.failure)
      : license = null,
        fingerprint = null;

  final String? license;
  final IssueFailure? failure;
  final String? fingerprint;

  bool get ok => license != null;
  String get message => failure == null ? '' : messageFor(failure!);
}

/// Signature of the function that issues (injectable for tests).
typedef IssueRunner = Future<int> Function(IssueArgs args, IssueLicenseIo io);

class IssuerService {
  IssuerService({IssueRunner? runner, DateTime Function()? now})
      : _runner = runner ?? runIssueLicense,
        _now = now;

  final IssueRunner _runner;
  final DateTime Function()? _now;

  Future<IssueOutcome> issue(IssueRequest request) async {
    final machineId = normalizeMachineId(request.machineId);
    if (!isValidMachineId(request.machineId)) {
      return const IssueOutcome.failed(IssueFailure.badMachineId);
    }
    final edition = request.edition;
    if (edition == null) {
      return const IssueOutcome.failed(IssueFailure.badInput);
    }
    if (!isValidReference(request.reference)) {
      return const IssueOutcome.failed(IssueFailure.badReference);
    }
    final modules = request.modules;
    if (modules.length > kMaxModules ||
        modules.toSet().length != modules.length ||
        !modules.every(isValidModuleTag)) {
      return const IssueOutcome.failed(IssueFailure.badModule);
    }
    final keyPath = request.privateKeyPath.trim();
    if (keyPath.isEmpty) {
      return const IssueOutcome.failed(IssueFailure.noKeyPath);
    }
    if (!File(keyPath).existsSync()) {
      return const IssueOutcome.failed(IssueFailure.keyMissing);
    }

    final ledgerOverride = request.ledgerPath?.trim();
    final parsed = parseIssueArgs([
      keyPath,
      machineId,
      '--edition=${edition.wire}',
      if (modules.isNotEmpty) '--modules=${modules.join(',')}',
      '--license-id=${request.reference.trim()}',
      if (ledgerOverride != null && ledgerOverride.isNotEmpty)
        '--ledger=$ledgerOverride',
    ]);
    final args = parsed.args;
    if (args == null) {
      return const IssueOutcome.failed(IssueFailure.badInput);
    }

    final ledgerPath =
        effectiveLedgerPath(keyPath, override: args.ledgerPath);
    String? captured;
    var orderViolated = false;
    final io = IssueLicenseIo(
      out: (line) {
        // Ledger first, key second: refuse a licence whose row is not there yet.
        final ledgerReady = _ledgerHasFingerprint(ledgerPath, line);
        if (!ledgerReady) {
          orderViolated = true;
          return;
        }
        captured = line;
      },
      err: (_) {}, // never logged
      now: _now,
    );

    final int code;
    try {
      code = await _runner(args, io);
    } on FormatException {
      return const IssueOutcome.failed(IssueFailure.keyCorrupt);
    } on PathNotFoundException {
      return const IssueOutcome.failed(IssueFailure.keyMissing);
    } on FileSystemException {
      return const IssueOutcome.failed(IssueFailure.keyMissing);
    } on Object {
      return const IssueOutcome.failed(IssueFailure.unexpected);
    }

    switch (code) {
      case kIssueExitOk:
        final license = captured;
        if (orderViolated || license == null) {
          return const IssueOutcome.failed(IssueFailure.ledgerWriteFailed);
        }
        return IssueOutcome.success(license);
      case kIssueExitBadInput:
        return const IssueOutcome.failed(IssueFailure.badInput);
      case kIssueExitBadKey:
        return const IssueOutcome.failed(IssueFailure.keyCorrupt);
      case kIssueExitIoFailed:
        return const IssueOutcome.failed(IssueFailure.ledgerWriteFailed);
      case kIssueExitInsideRepo:
        return const IssueOutcome.failed(IssueFailure.ledgerInsideRepo);
      default:
        return const IssueOutcome.failed(IssueFailure.unexpected);
    }
  }
}

bool _ledgerHasFingerprint(String ledgerPath, String license) {
  try {
    final file = File(ledgerPath);
    if (!file.existsSync()) return false;
    final fp = licenseFingerprint(license);
    return file
        .readAsLinesSync()
        .any((line) => line.endsWith(',$fp'));
  } on Object {
    return false;
  }
}
