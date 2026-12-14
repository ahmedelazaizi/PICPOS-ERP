// FYA-A: shared logic of the fiscal-year activation issuer tools.
// Used by generate_fya_keypair.dart and issue_fy_activation.dart and by their
// tests. Everything that touches the private key lives here, in tool/, never in
// lib/: the app ships a verifier only.
//
// Rules (issuer_tool_spec.md):
//  - the private key file and the ledger are written outside any git tree;
//  - the seed is never printed, logged, put in an error message or in the ledger;
//  - the key file is the seed encrypted with AES-256-GCM under an Argon2id key
//    derived from a passphrase (>= 16 characters), both from `cryptography`;
//  - the passphrase is only read interactively, never from an argument or the
//    environment.

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_verifier.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_issue_args.dart';

/// Argon2id cost. [production] follows the OWASP minimum (19 MiB, 2 passes).
class FyKdfParams {
  const FyKdfParams({
    required this.memoryKb,
    required this.iterations,
    required this.parallelism,
  });
  static const FyKdfParams production =
      FyKdfParams(memoryKb: 19456, iterations: 2, parallelism: 1);
  final int memoryKb;
  final int iterations;
  final int parallelism;
}

class FyKeyFileException implements Exception {
  const FyKeyFileException();
  @override
  String toString() => 'FyKeyFileException';
}

/// Side effects of the tools, injectable so tests never touch a terminal.
class FyIssuerIo {
  FyIssuerIo({
    required this.readPassphrase,
    required this.out,
    required this.err,
    this.randomBytes = _secureBytes,
    DateTime Function()? now,
    this.confirm,
    this.kdf = FyKdfParams.production,
    this.debugTamperSignature,
  }) : now = now ?? DateTime.now;

  /// Returns the passphrase typed without echo, or null when none can be read.
  final Future<String?> Function(String prompt) readPassphrase;
  final void Function(String line) out;
  final void Function(String line) err;
  final List<int> Function(int n) randomBytes;
  final DateTime Function() now;

  /// Asks a yes/no question. Null = no terminal: warnings are refused.
  final Future<bool> Function(String question)? confirm;
  final FyKdfParams kdf;

  /// Test hook: alters the signature to prove the self-check refuses to print.
  final List<int> Function(List<int> signature)? debugTamperSignature;
}

List<int> _secureBytes(int n) {
  final r = Random.secure();
  return List<int>.generate(n, (_) => r.nextInt(256));
}

// ---------------------------------------------------------------- key file

String _aad(int kid, FyKdfParams k, String saltB64) =>
    'PICPOS-FYA-KEY|1|$kid|${k.memoryKb}|${k.iterations}|${k.parallelism}|$saltB64';

Future<SecretKey> _derive(String passphrase, FyKdfParams k, List<int> salt) =>
    Argon2id(
      parallelism: k.parallelism,
      memory: k.memoryKb,
      iterations: k.iterations,
      hashLength: 32,
    ).deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: salt);

String _b64u(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List _unb64u(Object? value) {
  if (value is! String || value.isEmpty || value.contains('=')) {
    throw const FyKeyFileException();
  }
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) {
    throw const FyKeyFileException();
  }
  return Uint8List.fromList(
      base64Url.decode(value.padRight((value.length + 3) ~/ 4 * 4, '=')));
}

/// `{v, kid, kdf:{alg,mem,iter,par,salt}, nonce, ciphertext}` as JSON text.
Future<String> encryptFyKeyFile({
  required List<int> seed,
  required int kid,
  required String passphrase,
  required FyKdfParams kdf,
  required List<int> Function(int n) randomBytes,
}) async {
  final salt = randomBytes(16);
  final nonce = randomBytes(12);
  final saltB64 = _b64u(salt);
  final key = await _derive(passphrase, kdf, salt);
  final box = await AesGcm.with256bits().encrypt(
    seed,
    secretKey: key,
    nonce: nonce,
    aad: utf8.encode(_aad(kid, kdf, saltB64)),
  );
  return const JsonEncoder.withIndent('  ').convert({
    'v': 1,
    'kid': kid,
    'kdf': {
      'alg': 'argon2id',
      'mem': kdf.memoryKb,
      'iter': kdf.iterations,
      'par': kdf.parallelism,
      'salt': saltB64,
    },
    'nonce': _b64u(nonce),
    'ciphertext': _b64u([...box.cipherText, ...box.mac.bytes]),
  });
}

/// Any failure (wrong passphrase, tampering, malformed file, absurd cost) is
/// the same [FyKeyFileException]: no oracle, no detail.
Future<({Uint8List seed, int kid})> decryptFyKeyFile(
    String json, String passphrase) async {
  try {
    final doc = jsonDecode(json);
    if (doc is! Map || doc['v'] != 1) throw const FyKeyFileException();
    final kid = doc['kid'];
    final kdfDoc = doc['kdf'];
    if (kid is! int || kid < 1 || kid > 15 || kdfDoc is! Map) {
      throw const FyKeyFileException();
    }
    final mem = kdfDoc['mem'];
    final iter = kdfDoc['iter'];
    final par = kdfDoc['par'];
    if (kdfDoc['alg'] != 'argon2id' ||
        mem is! int ||
        iter is! int ||
        par is! int ||
        par < 1 ||
        par > 8 ||
        mem < 8 * par ||
        mem > 262144 ||
        iter < 1 ||
        iter > 10) {
      throw const FyKeyFileException();
    }
    final salt = _unb64u(kdfDoc['salt']);
    final nonce = _unb64u(doc['nonce']);
    final sealed = _unb64u(doc['ciphertext']);
    if (salt.length != 16 || nonce.length != 12 || sealed.length != 48) {
      throw const FyKeyFileException();
    }
    final params =
        FyKdfParams(memoryKb: mem, iterations: iter, parallelism: par);
    final key = await _derive(passphrase, params, salt);
    final seed = await AesGcm.with256bits().decrypt(
      SecretBox(
        sealed.sublist(0, 32),
        nonce: nonce,
        mac: Mac(sealed.sublist(32)),
      ),
      secretKey: key,
      aad: utf8.encode(_aad(kid, params, kdfDoc['salt'] as String)),
    );
    if (seed.length != 32) throw const FyKeyFileException();
    return (seed: Uint8List.fromList(seed), kid: kid);
  } on Object {
    throw const FyKeyFileException();
  }
}

// ------------------------------------------------------------- path rules

/// True when [path] (or any ancestor, also after resolving links) holds a
/// `.git` entry: file for a worktree, directory for a clone.
bool isInsideGitTree(String path) {
  final abs = p.normalize(p.absolute(path));
  return _hasGitAncestor(abs) || _hasGitAncestor(_canonical(abs));
}

bool _hasGitAncestor(String path) {
  var dir = path;
  while (true) {
    if (FileSystemEntity.typeSync(p.join(dir, '.git'), followLinks: false) !=
        FileSystemEntityType.notFound) {
      return true;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return false;
    dir = parent;
  }
}

/// Resolves symlinks / junctions of the deepest existing ancestor.
String _canonical(String abs) {
  final rest = <String>[];
  var cur = abs;
  while (!FileSystemEntity.isDirectorySync(cur) &&
      !FileSystemEntity.isFileSync(cur)) {
    final parent = p.dirname(cur);
    if (parent == cur) return abs;
    rest.insert(0, p.basename(cur));
    cur = parent;
  }
  try {
    final resolved = FileSystemEntity.isDirectorySync(cur)
        ? Directory(cur).resolveSymbolicLinksSync()
        : File(cur).resolveSymbolicLinksSync();
    return p.normalize(p.joinAll([resolved, ...rest]));
  } on FileSystemException {
    return abs;
  }
}

const String _insideRepoMessage =
    'مرفوض: المسار داخل مستودع git. المفتاح الخاص وسجل الإصدارات يُكتبان خارج المستودع حصراً.';

// ----------------------------------------------------------------- keygen

String _fingerprint(List<int> publicKey) =>
    sha256.convert(publicKey).toString().substring(0, 16);

Future<int> runFyKeygen(FyKeygenArgs args, FyIssuerIo io) async {
  final outPath = p.normalize(p.absolute(args.outPath));
  if (isInsideGitTree(outPath)) {
    io.err(_insideRepoMessage);
    return kFyExitInsideRepo;
  }
  if (FileSystemEntity.typeSync(outPath, followLinks: false) !=
      FileSystemEntityType.notFound) {
    io.err('مرفوض: الملف الهدف موجود أو هو مجلد. لا يُستبدل مفتاح قائم.');
    return kFyExitBadInput;
  }

  final first = await io.readPassphrase(
      'عبارة المرور (لا تقل عن $kFyMinPassphraseLength حرفاً): ');
  if (first == null) {
    io.err('تعذّر قراءة عبارة المرور: يلزم طرفية تفاعلية.');
    return kFyExitBadInput;
  }
  if (first.runes.length < kFyMinPassphraseLength) {
    io.err('عبارة المرور أقصر من $kFyMinPassphraseLength حرفاً.');
    return kFyExitBadInput;
  }
  final second = await io.readPassphrase('أعد كتابة عبارة المرور: ');
  if (second != first) {
    io.err('العبارتان غير متطابقتين.');
    return kFyExitBadInput;
  }

  Uint8List? seed;
  try {
    seed = Uint8List.fromList(io.randomBytes(32));
    if (seed.length != 32) throw StateError('entropy source');
    final keyPair = await Ed25519().newKeyPairFromSeed(seed);
    final publicKey = (await keyPair.extractPublicKey()).bytes;
    final json = await encryptFyKeyFile(
      seed: seed,
      kid: args.kid,
      passphrase: first,
      kdf: io.kdf,
      randomBytes: io.randomBytes,
    );

    Directory(p.dirname(outPath)).createSync(recursive: true);
    final file = File(outPath)..createSync(exclusive: true);
    try {
      file.writeAsStringSync(json, flush: true);
      // The file must be usable: decrypt it back and compare the public key.
      final back = await decryptFyKeyFile(file.readAsStringSync(), first);
      final backPub =
          (await (await Ed25519().newKeyPairFromSeed(back.seed)).extractPublicKey())
              .bytes;
      if (back.kid != args.kid || _b64u(backPub) != _b64u(publicKey)) {
        throw const FyKeyFileException();
      }
    } on Object {
      if (file.existsSync()) file.deleteSync();
      io.err('فشل كتابة الملف المشفّر أو التحقق منه؛ لم يُحتفظ بأي ملف.');
      return kFyExitSelfCheckFailed;
    }

    io.out('kid=${args.kid}');
    io.out('public key (base64url): ${_b64u(publicKey)}');
    io.out('fingerprint: ${_fingerprint(publicKey)}');
    io.out('الملف المشفّر: $outPath');
    return kFyExitOk;
  } on Object {
    io.err('فشل توليد المفتاح.');
    return kFyExitIoFailed;
  } finally {
    seed?.fillRange(0, seed.length, 0);
  }
}

// ------------------------------------------------------------------ issue

const String ledgerHeader =
    'issued_at_utc,company,machine_id,fy_start,kid,nonce_hex,code_fp,'
    'expires_at_utc,code';

/// RFC 4180 quoting plus neutralising of spreadsheet formulas.
String csvField(String value) {
  var v = value;
  if (RegExp(r'^[=+\-@\t\r]').hasMatch(v)) v = "'$v";
  if (RegExp(r'[",\r\n]').hasMatch(v)) v = '"${v.replaceAll('"', '""')}"';
  return v;
}

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
String _stamp(DateTime d) => '${_date(d)} ${_two(d.hour)}:${_two(d.minute)} UTC';

String _dashedMachineId(String id) => [
      for (var i = 0; i < 16; i += 4) id.substring(i, i + 4),
    ].join('-');

Future<int> runFyIssue(FyIssueArgs args, FyIssuerIo io) async {
  final keyPath = p.normalize(p.absolute(args.keyPath));
  final ledgerPath = p.normalize(p.absolute(
      args.ledgerPath ?? p.join(p.dirname(keyPath), 'issued_codes.csv')));
  if (isInsideGitTree(keyPath) || isInsideGitTree(ledgerPath)) {
    io.err(_insideRepoMessage);
    return kFyExitInsideRepo;
  }
  final keyFile = File(keyPath);
  if (!keyFile.existsSync()) {
    io.err('ملف المفتاح غير موجود.');
    return kFyExitBadInput;
  }

  final nowUtc = io.now().toUtc();
  final warnings = fyStartWarnings(args.fyStart, nowUtc);
  if (warnings.isNotEmpty) {
    for (final w in warnings) {
      io.err('تحذير: $w.');
    }
    final ok = await io.confirm?.call('المتابعة رغم التحذير؟ (y/N) ') ?? false;
    if (!ok) {
      io.err('أُلغي الإصدار.');
      return kFyExitBadInput;
    }
  }

  final passphrase = await io.readPassphrase('عبارة المرور: ');
  if (passphrase == null) {
    io.err('تعذّر قراءة عبارة المرور: يلزم طرفية تفاعلية.');
    return kFyExitBadInput;
  }

  Uint8List? seed;
  try {
    final ({Uint8List seed, int kid}) opened;
    try {
      opened = await decryptFyKeyFile(keyFile.readAsStringSync(), passphrase);
    } on Object {
      io.err('عبارة المرور خاطئة');
      return kFyExitDecryptFailed;
    }
    seed = opened.seed;

    final algorithm = Ed25519();
    final keyPair = await algorithm.newKeyPairFromSeed(seed);
    final publicKey = (await keyPair.extractPublicKey()).bytes;

    final issuedAt = DateTime.utc(
        nowUtc.year, nowUtc.month, nowUtc.day, nowUtc.hour); // floor to hour
    final nonceBytes = io.randomBytes(4);
    final nonce = (nonceBytes[0] << 24) |
        (nonceBytes[1] << 16) |
        (nonceBytes[2] << 8) |
        nonceBytes[3];
    final payload = FyActivationPayload.forDates(
      kid: opened.kid,
      machineId: args.machineId,
      fyStart: args.fyStart,
      issuedAtUtc: issuedAt,
      nonce: nonce,
    );
    var signature = (await algorithm.sign(signedMessage(payload),
            keyPair: keyPair))
        .bytes;
    final tamper = io.debugTamperSignature;
    if (tamper != null) signature = tamper(signature);
    final code = FyCodeText.encode(payload, signature);

    // Self-check before anything is printed or recorded.
    final check = await FyActivationVerifier({opened.kid: _b64u(publicKey)})
        .verify(code, machineId: args.machineId, nowUtc: nowUtc);
    final checked = check.payload;
    if (checked == null ||
        !_sameBytes(checked.toBytes(), payload.toBytes()) ||
        checked.fyStart.year != args.fyStart.year ||
        checked.fyStart.month != args.fyStart.month ||
        checked.fyStart.day != args.fyStart.day) {
      io.err('فشل التحقق الذاتي من الرمز الناتج؛ لم يُطبع شيء ولم يُسجَّل.');
      return kFyExitSelfCheckFailed;
    }

    final fp = FyCodeText.fingerprint(code);
    try {
      final ledger = File(ledgerPath);
      Directory(p.dirname(ledgerPath)).createSync(recursive: true);
      final fresh = !ledger.existsSync() || ledger.lengthSync() == 0;
      final row = [
        nowUtc.toIso8601String(),
        csvField(args.company),
        args.machineId,
        _date(args.fyStart),
        '${opened.kid}',
        payload.nonceHex,
        fp,
        payload.expiresAtUtc.toIso8601String(),
        code,
      ].join(',');
      ledger.writeAsStringSync(
        '${fresh ? '$ledgerHeader\n' : ''}$row\n',
        mode: FileMode.append,
        flush: true,
      );
    } on Object {
      io.err('تعذّرت كتابة سجل الإصدارات؛ لم يُطبع الرمز.');
      return kFyExitIoFailed;
    }

    final machine = _dashedMachineId(args.machineId);
    final groups = code.split('-');
    final rows = <String>[
      for (var i = 0; i < groups.length; i += 9)
        groups.sublist(i, min(i + 9, groups.length)).join('-'),
    ];
    io.out('الشركة: ${args.company}');
    io.out('رقم الجهاز: $machine');
    io.out('السنة تبدأ: ${_date(args.fyStart)}');
    io.out('صالح حتى: ${_stamp(payload.expiresAtUtc)} (7 أيام من الإصدار)');
    io.out('الرمز:');
    rows.forEach(io.out);
    io.out('');
    io.out('--- نص للعميل ---');
    io.out('رمز تفعيل السنة المالية التي تبدأ في ${_date(args.fyStart)} '
        'لجهازكم $machine.');
    io.out('صالح لمرة واحدة حتى ${_date(payload.expiresAtUtc)}. افتح '
        '«السنوات المالية» ← «سنة مالية جديدة» والصق الرمز كاملاً.');
    return kFyExitOk;
  } on Object {
    io.err('فشل الإصدار.');
    return kFyExitIoFailed;
  } finally {
    seed?.fillRange(0, seed.length, 0);
  }
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------- terminal

/// Reads one line without echo. Returns null when stdin is not a terminal, so
/// the passphrase can never be piped in from a script or a log.
Future<String?> readPassphraseFromTerminal(String prompt) async {
  if (!stdin.hasTerminal) return null;
  stdout.write(prompt);
  final previous = stdin.echoMode;
  try {
    stdin.echoMode = false;
    return stdin.readLineSync(encoding: utf8);
  } finally {
    stdin.echoMode = previous;
    stdout.writeln();
  }
}

Future<bool> confirmFromTerminal(String question) async {
  if (!stdin.hasTerminal) return false;
  stdout.write(question);
  final answer = stdin.readLineSync(encoding: utf8)?.trim().toLowerCase();
  return answer == 'y';
}
