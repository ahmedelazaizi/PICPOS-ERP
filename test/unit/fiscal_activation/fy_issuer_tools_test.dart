// FYA-A: the issuer tools (key generation and issuing) end to end, with key pairs
// generated inside each test and a cheap Argon2id setting. The private key must
// never appear in any output, error, ledger or file other than its encrypted
// file; the tools refuse any path inside a git tree.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_verifier.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_issue_args.dart';

import '../../../tool/license/fy_issuer_support.dart';

const _cheap = FyKdfParams(memoryKb: 16, iterations: 1, parallelism: 1);
const _pass = 'correct horse battery staple';
const _machine = '0123456789ABCDEF';
final _now = DateTime.utc(2026, 12, 14, 10, 30, 45);

/// Scripted entropy: queued blocks first, then a seeded generator.
class _Entropy {
  _Entropy([List<List<int>> queue = const []]) : _queue = [...queue];
  final List<List<int>> _queue;
  final Random _rnd = Random(20261214);
  final List<List<int>> served = [];
  List<int> call(int n) {
    final b = _queue.isNotEmpty
        ? _queue.removeAt(0)
        : List<int>.generate(n, (_) => _rnd.nextInt(256));
    expect(b.length, n);
    served.add(b);
    return b;
  }
}

class _Harness {
  _Harness({
    List<String?> passphrases = const [_pass, _pass],
    _Entropy? entropy,
    this.confirmAnswer,
    List<int> Function(List<int>)? tamper,
    DateTime? now,
  })  : entropy = entropy ?? _Entropy(),
        _passphrases = [...passphrases] {
    io = FyIssuerIo(
      readPassphrase: (prompt) async {
        prompts.add(prompt);
        return _passphrases.isEmpty ? null : _passphrases.removeAt(0);
      },
      out: out.add,
      err: err.add,
      randomBytes: this.entropy.call,
      now: () => now ?? _now,
      confirm: confirmAnswer == null ? null : (q) async => confirmAnswer!,
      kdf: _cheap,
      debugTamperSignature: tamper,
    );
  }
  final _Entropy entropy;
  final bool? confirmAnswer;
  final List<String?> _passphrases;
  final List<String> prompts = [];
  final List<String> out = [];
  final List<String> err = [];
  late final FyIssuerIo io;
  String get everything => [...out, ...err, ...prompts].join('\n');
}

String _b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');
String _hex(List<int> b) =>
    b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

/// Every textual spelling of a secret that must never be found.
List<String> _spellings(List<int> secret) => [
      _b64u(secret),
      base64.encode(secret),
      base64Url.encode(secret),
      _hex(secret),
      _hex(secret).toUpperCase(),
    ];

void _expectNoSecret(String haystack, List<int> secret, {String? where}) {
  for (final s in _spellings(secret)) {
    expect(haystack.contains(s), isFalse, reason: 'secret leaked in ${where ?? 'output'}');
  }
}

String _publicKeyFrom(List<String> out) {
  final line = out.firstWhere((l) => l.startsWith('public key (base64url): '));
  return line.substring('public key (base64url): '.length).trim();
}

Future<String> _publicKeyOfSeed(List<int> seed) async =>
    _b64u((await (await Ed25519().newKeyPairFromSeed(seed)).extractPublicKey())
        .bytes);

String _codeFrom(List<String> out) {
  final i = out.indexOf('الرمز:');
  expect(i, greaterThanOrEqualTo(0));
  final lines = <String>[];
  for (var j = i + 1; j < out.length && out[j].isNotEmpty; j++) {
    lines.add(out[j]);
  }
  return lines.join('-');
}

void main() {
  late Directory tmp;
  late String keyPath;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('fya_tools_');
    expect(isInsideGitTree(tmp.path), isFalse,
        reason: 'the temp directory must be outside any git tree');
    keyPath = '${tmp.path}${Platform.pathSeparator}keys${Platform.pathSeparator}fy_key_1.enc';
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<({_Harness h, List<int> seed})> keygen({
    int kid = 1,
    String? path,
    List<String?> passphrases = const [_pass, _pass],
  }) async {
    final seed = List<int>.generate(32, (i) => (i * 7 + 3) & 0xFF);
    final h = _Harness(
      passphrases: passphrases,
      entropy: _Entropy([seed]),
    );
    final code = await runFyKeygen(
        FyKeygenArgs(kid: kid, outPath: path ?? keyPath), h.io);
    expect(code, kFyExitOk, reason: h.everything);
    return (h: h, seed: seed);
  }

  group('key generation', () {
    test('writes only an encrypted file and prints only the public key',
        () async {
      final r = await keygen();
      final file = File(keyPath);
      expect(file.existsSync(), isTrue);

      final content = file.readAsStringSync();
      final doc = jsonDecode(content) as Map<String, dynamic>;
      expect(doc.keys,
          containsAll(['v', 'kid', 'kdf', 'nonce', 'ciphertext']));
      expect(doc['kid'], 1);
      expect((doc['kdf'] as Map)['alg'], 'argon2id');
      _expectNoSecret(content, r.seed, where: 'key file');
      expect(content.contains(_pass), isFalse);

      _expectNoSecret(r.h.everything, r.seed);
      expect(r.h.everything.contains(_pass), isFalse);
      expect(_publicKeyFrom(r.h.out), await _publicKeyOfSeed(r.seed));
      expect(r.h.out.any((l) => RegExp(r'^fingerprint: [0-9a-f]{16}$').hasMatch(l)),
          isTrue);
      expect(r.h.err, isEmpty);
    });

    test('the encrypted file decrypts back with the passphrase only', () async {
      final r = await keygen();
      final text = File(keyPath).readAsStringSync();
      final back = await decryptFyKeyFile(text, _pass);
      expect(back.seed, r.seed);
      expect(back.kid, 1);
      await expectLater(decryptFyKeyFile(text, '${_pass}x'),
          throwsA(isA<FyKeyFileException>()));
    });

    test('a tampered key file never decrypts (kid, cost and ciphertext are bound)',
        () async {
      await keygen();
      final doc = jsonDecode(File(keyPath).readAsStringSync()) as Map<String, dynamic>;
      Map<String, dynamic> copy() =>
          jsonDecode(jsonEncode(doc)) as Map<String, dynamic>;

      final kid = copy()..['kid'] = 2;
      final iter = copy();
      (iter['kdf'] as Map)['iter'] = 2;
      final ct = copy();
      final raw = base64Url.decode(base64Url.normalize(ct['ciphertext'] as String));
      raw[0] ^= 1;
      ct['ciphertext'] = _b64u(raw);
      final huge = copy();
      (huge['kdf'] as Map)['mem'] = 1 << 30;
      final noKdf = copy()..remove('kdf');

      for (final bad in [kid, iter, ct, huge, noKdf]) {
        await expectLater(decryptFyKeyFile(jsonEncode(bad), _pass),
            throwsA(isA<FyKeyFileException>()));
      }
      for (final junk in ['', 'not json', '[]', '{}']) {
        await expectLater(decryptFyKeyFile(junk, _pass),
            throwsA(isA<FyKeyFileException>()));
      }
    });

    test('weak, mismatching or missing passphrases are refused and nothing is written',
        () async {
      for (final p in <List<String?>>[
        ['short', 'short'],
        ['a' * 15, 'a' * 15],
        [_pass, '$_pass!'],
        [null],
      ]) {
        final h = _Harness(passphrases: p);
        expect(await runFyKeygen(FyKeygenArgs(kid: 1, outPath: keyPath), h.io),
            kFyExitBadInput,
            reason: '$p');
        expect(File(keyPath).existsSync(), isFalse);
        expect(h.entropy.served, isEmpty, reason: 'no key made before the passphrase is accepted');
      }
    });

    test('exactly 16 characters is accepted', () async {
      await keygen(passphrases: ['x' * 16, 'x' * 16]);
    });

    test('an existing key file is never overwritten', () async {
      await keygen();
      final before = File(keyPath).readAsStringSync();
      final h = _Harness();
      expect(await runFyKeygen(FyKeygenArgs(kid: 1, outPath: keyPath), h.io),
          kFyExitBadInput);
      expect(File(keyPath).readAsStringSync(), before);
    });

    test('refuses any path inside a git tree with exit 77 and creates nothing',
        () async {
      final repo = Directory('${tmp.path}/repo')..createSync();
      Directory('${repo.path}/.git').createSync();
      final worktree = Directory('${tmp.path}/wt')..createSync();
      File('${worktree.path}/.git').writeAsStringSync('gitdir: elsewhere');
      Directory('${tmp.path}/ok').createSync();

      final inside = <String>[
        '${repo.path}/keys/k.enc',
        '${repo.path}/k.enc',
        '${repo.path}/deep/er/k.enc',
        '${worktree.path}/k.enc',
        '${tmp.path}/ok/../repo/k.enc',
        '${Directory.current.path}/build/fya_should_not_exist.enc',
        'relative_in_cwd_fya_should_not_exist.enc',
      ];
      for (final path in inside) {
        final h = _Harness();
        expect(await runFyKeygen(FyKeygenArgs(kid: 1, outPath: path), h.io),
            kFyExitInsideRepo,
            reason: path);
        expect(File(path).existsSync(), isFalse, reason: path);
        expect(h.prompts, isEmpty, reason: 'refused before asking anything');
        expect(h.entropy.served, isEmpty);
      }
      expect(Directory('${repo.path}/keys').existsSync(), isFalse);
      expect(Directory('${repo.path}/deep').existsSync(), isFalse);
    });

    test('a link that leads into a git tree is refused (when links can be made)',
        () async {
      final repo = Directory('${tmp.path}/repo2')..createSync();
      Directory('${repo.path}/.git').createSync();
      final link = Link('${tmp.path}/sneaky');
      try {
        link.createSync(repo.path);
      } on FileSystemException {
        markTestSkipped('symbolic links not permitted here');
        return;
      }
      final h = _Harness();
      expect(
          await runFyKeygen(
              FyKeygenArgs(kid: 1, outPath: '${link.path}/k.enc'), h.io),
          kFyExitInsideRepo);
      expect(File('${repo.path}/k.enc').existsSync(), isFalse);
    });
  });

  group('issuing', () {
    FyIssueArgs args({
      String machine = _machine,
      DateTime? start,
      String company = 'Example Co',
      String? ledger,
      String? key,
    }) =>
        FyIssueArgs(
          keyPath: key ?? keyPath,
          machineId: machine,
          fyStart: start ?? DateTime.utc(2027, 1, 1),
          company: company,
          ledgerPath: ledger,
        );

    String ledgerPath() => '${File(keyPath).parent.path}${Platform.pathSeparator}issued_codes.csv';

    test('the code verifies with the matching public key and nothing leaks',
        () async {
      final k = await keygen();
      final pub = _publicKeyFrom(k.h.out);
      final h = _Harness(passphrases: [_pass]);
      expect(await runFyIssue(args(), h.io), kFyExitOk, reason: h.everything);

      final code = _codeFrom(h.out);
      final r = await FyActivationVerifier({1: pub}).verify(code,
          machineId: _machine, nowUtc: _now);
      expect(r.isValid, isTrue, reason: '${r.rejection}');
      expect(r.payload!.fyStart, DateTime.utc(2027, 1, 1));
      expect(r.payload!.issuedAtUtc, DateTime.utc(2026, 12, 14, 10));
      expect(r.payload!.subjectHex, _machine);

      // other machine / other key: refused
      expect((await FyActivationVerifier({1: pub}).verify(code,
              machineId: 'FEDCBA9876543210', nowUtc: _now))
          .rejection, FyActivationRejection.wrongCompany);

      _expectNoSecret(h.everything, k.seed);
      expect(h.everything.contains(_pass), isFalse);
      expect(h.out.join('\n'), contains('0123-4567-89AB-CDEF'));
      expect(h.out.join('\n'), contains('2027-01-01'));
      expect(h.out.join('\n'), contains('2026-12-21 10:00 UTC'));
    });

    test('the ledger records the issue, quotes hostile text, and holds no secret',
        () async {
      final k = await keygen();
      final h = _Harness(passphrases: [_pass, _pass]);
      const hostile = '=HYPERLINK("http://x"),Evil "Co"';
      expect(await runFyIssue(args(company: hostile), h.io), kFyExitOk);
      expect(await runFyIssue(args(company: 'Second'), h.io), kFyExitOk);

      final ledger = File(ledgerPath()).readAsStringSync();
      final lines = ledger.trimRight().split('\n');
      expect(lines.first, ledgerHeader);
      expect(lines.length, 3);
      expect(lines[1], contains('"\'=HYPERLINK(""http://x""),Evil ""Co"""'));
      expect(lines[1], contains(_machine));
      expect(lines[1], contains('2027-01-01'));
      final code = _codeFrom(h.out);
      expect(ledger, contains(code));
      expect(ledger, contains(FyCodeText.fingerprint(code)));
      expect(ledger.split('\n')[1].split(',').last, isNot(contains(' ')));
      _expectNoSecret(ledger, k.seed, where: 'ledger');
      expect(ledger.contains(_pass), isFalse);

      // a fresh nonce per issue: two distinct codes
      final codes = RegExp(r'([A-Z2-7]{5}-){26}[A-Z2-7]{5}')
          .allMatches(ledger)
          .map((m) => m.group(0))
          .toSet();
      expect(codes.length, 2);
    });

    test('golden vector: the issuer reproduces the shared code byte for byte',
        () async {
      final g = jsonDecode(
              File('test/fixtures/fy_activation_golden.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(g['marker'], 'TEST-ONLY');
      final seed = base64Url.decode(
          base64Url.normalize(g['test_only_seed_b64url'] as String));
      final v = (g['vectors'] as List).cast<Map<String, dynamic>>().firstWhere(
          (x) => x['name'] == 'typical');
      expect(v['kid'], 1);
      final nonce = v['nonce'] as int;

      final kg = _Harness(entropy: _Entropy([seed]));
      expect(await runFyKeygen(FyKeygenArgs(kid: 1, outPath: keyPath), kg.io),
          kFyExitOk);
      expect(_publicKeyFrom(kg.out), g['test_only_public_key_b64url']);

      final h = _Harness(
        passphrases: [_pass],
        entropy: _Entropy([
          [(nonce >> 24) & 255, (nonce >> 16) & 255, (nonce >> 8) & 255, nonce & 255],
        ]),
        now: kFyHourEpoch.add(Duration(hours: v['issued_at_hours'] as int, minutes: 41)),
      );
      expect(
          await runFyIssue(
              args(machine: v['machine_id'] as String, start: DateTime.parse('${v['fy_start']}T00:00:00Z')),
              h.io),
          kFyExitOk,
          reason: h.everything);
      expect(_codeFrom(h.out), v['code']);
    });

    test('a wrong passphrase gives exit 65 with no detail, no code and no ledger',
        () async {
      await keygen();
      final h = _Harness(passphrases: ['wrong passphrase value']);
      expect(await runFyIssue(args(), h.io), kFyExitDecryptFailed);
      expect(h.out, isEmpty);
      expect(h.err, ['عبارة المرور خاطئة']);
      expect(File(ledgerPath()).existsSync(), isFalse);
    });

    test('no terminal for the passphrase: exit 64', () async {
      await keygen();
      final h = _Harness(passphrases: []);
      expect(await runFyIssue(args(), h.io), kFyExitBadInput);
      expect(h.out, isEmpty);
    });

    test('a failed self-check prints nothing and records nothing (exit 70)',
        () async {
      final k = await keygen();
      final h = _Harness(
        passphrases: [_pass],
        tamper: (s) => [...s]..[5] ^= 1,
      );
      expect(await runFyIssue(args(), h.io), kFyExitSelfCheckFailed);
      expect(h.out, isEmpty);
      expect(File(ledgerPath()).existsSync(), isFalse);
      _expectNoSecret(h.everything, k.seed);
    });

    test('paths inside a git tree are refused (exit 77): key and ledger',
        () async {
      await keygen();
      final repo = Directory('${tmp.path}/repo')..createSync();
      Directory('${repo.path}/.git').createSync();

      final h1 = _Harness(passphrases: [_pass]);
      expect(await runFyIssue(args(ledger: '${repo.path}/issued.csv'), h1.io),
          kFyExitInsideRepo);
      expect(h1.out, isEmpty);
      expect(h1.prompts, isEmpty);
      expect(File('${repo.path}/issued.csv').existsSync(), isFalse);

      File(keyPath).copySync('${repo.path}/copy.enc');
      final h2 = _Harness(passphrases: [_pass]);
      expect(await runFyIssue(args(key: '${repo.path}/copy.enc'), h2.io),
          kFyExitInsideRepo);
      expect(h2.out, isEmpty);
    });

    test('a missing key file is bad input', () async {
      final h = _Harness(passphrases: [_pass]);
      expect(await runFyIssue(args(), h.io), kFyExitBadInput);
    });

    test('warnings need an explicit yes', () async {
      await keygen();
      final odd = DateTime.utc(2027, 1, 15);

      final no = _Harness(passphrases: [_pass], confirmAnswer: false);
      expect(await runFyIssue(args(start: odd), no.io), kFyExitBadInput);
      expect(no.out, isEmpty);
      expect(no.prompts, isEmpty, reason: 'declined before the passphrase');

      final noTerminal = _Harness(passphrases: [_pass]);
      expect(await runFyIssue(args(start: odd), noTerminal.io), kFyExitBadInput);

      final yes = _Harness(passphrases: [_pass], confirmAnswer: true);
      expect(await runFyIssue(args(start: odd), yes.io), kFyExitOk);
      expect(yes.err.any((l) => l.contains('تحذير')), isTrue);
    });

    test('an explicit ledger outside the repo is honoured', () async {
      await keygen();
      final ledger = '${tmp.path}/ledgers/mine.csv';
      final h = _Harness(passphrases: [_pass]);
      expect(await runFyIssue(args(ledger: ledger), h.io), kFyExitOk);
      expect(File(ledger).existsSync(), isTrue);
      expect(File(ledgerPath()).existsSync(), isFalse);
    });

    test('the tool sources contain no private key material', () {
      for (final f in [
        'tool/license/fy_issuer_support.dart',
        'tool/license/generate_fya_keypair.dart',
        'tool/license/issue_fy_activation.dart',
      ]) {
        final src = File(f).readAsStringSync();
        expect(src.contains('BEGIN'), isFalse, reason: f);
        expect(RegExp(r"""['"][A-Za-z0-9_\-]{43}['"]""").hasMatch(src), isFalse,
            reason: f);
        // never print or interpolate the seed
        expect(RegExp(r'(out|err|print|writeln)\([^;]*seed').hasMatch(src),
            isFalse,
            reason: f);
      }
    });
  });
}
