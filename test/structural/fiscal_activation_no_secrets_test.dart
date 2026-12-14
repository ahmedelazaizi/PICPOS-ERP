// FYA-A structural guard for the fiscal-year activation code:
//  1. no hard-coded salt, private key or private-key PEM in lib/, tool/, test/
//     (the only exception is the fixture marked TEST-ONLY);
//  2. lib/core/fiscal_activation/** is pure (no dart:io, no Flutter, no lib/data)
//     and holds no signing code: the app verifies, it never issues;
//  3. the activation key and the license key are independent pairs: neither
//     verifier accepts what the other's key signs, and the TEST-ONLY key is in
//     no key list.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_keys.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_verifier.dart';
import 'package:picpos_erp/core/utils/license_encoding.dart';
import 'package:picpos_erp/services/license_service.dart';

const String _self = 'test/structural/fiscal_activation_no_secrets_test.dart';
const String _goldenPath = 'test/fixtures/fy_activation_golden.json';
const String _marker = 'TEST-ONLY';

/// Existing tests that assert / fake a PEM header for TLS code. They hold no
/// key: the allowance is for the PEM-header rule only, by exact path.
const Map<String, String> _pemHeaderAllowed = {
  'test/security/lan_tls_test.dart': 'asserts the header of a generated TLS key',
  'test/services/network_service_tls_test.dart': 'writes a fake PEM stub',
};

const Set<String> _scanExtensions = {
  '.dart', '.json', '.txt', '.md', '.yaml', '.yml', '.pem', '.key', '.env',
};
const Set<String> _skipDirs = {'.dart_tool', 'build', '.git', 'node_modules'};

class _Rule {
  const _Rule(this.name, this.pattern);
  final String name;
  final RegExp pattern;
}

final List<_Rule> _rules = [
  _Rule('PEM private key header', RegExp(r'BEGIN[A-Z ]*PRIVATE')),
  _Rule('hard-coded SALT constant', RegExp(r'\bSALT\s*=')),
  _Rule('_secretSalt / secretSalt', RegExp(r'[_]?[sS]ecretSalt')),
  _Rule(
    'private key / seed literal (base64)',
    RegExp(
      r'(private|secret|seed)\w*[' "'" r'"]?\s*[:=]\s*[' "'" r'"]'
      r'[A-Za-z0-9_\-+/]{43,44}={0,2}[' "'" r'"]',
      caseSensitive: false,
    ),
  ),
  _Rule(
    'private key / seed literal (hex)',
    RegExp(
      r'(private|secret|seed)\w*[' "'" r'"]?\s*[:=]\s*[' "'" r'"]'
      r'[0-9a-fA-F]{64}[' "'" r'"]',
      caseSensitive: false,
    ),
  ),
];

/// Findings for one file. [content] marked TEST-ONLY under test/fixtures/ is
/// the only file allowed to carry a key literal.
List<String> _findings(String rel, String content) {
  final out = <String>[];
  final isMarkedFixture = rel == _goldenPath && content.contains(_marker);
  final lines = const LineSplitter().convert(content);
  for (final rule in _rules) {
    final isPem = rule.name.startsWith('PEM');
    if (isPem && _pemHeaderAllowed.containsKey(rel)) continue;
    if (!isPem && !rule.name.startsWith('hard-coded') &&
        !rule.name.startsWith('_secret') && isMarkedFixture) {
      continue; // key-literal rules only; the fixture is exempt from those
    }
    for (var i = 0; i < lines.length; i++) {
      if (rule.pattern.hasMatch(lines[i])) {
        out.add('$rel:${i + 1}: ${rule.name}');
      }
    }
  }
  return out;
}

Map<String, String> _readTree(List<String> roots) {
  final files = <String, String>{};
  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = e.path.replaceAll('\\', '/');
      if (rel.split('/').any(_skipDirs.contains)) continue;
      final dot = rel.lastIndexOf('.');
      if (dot < 0 || !_scanExtensions.contains(rel.substring(dot))) continue;
      files[rel] = utf8.decode(e.readAsBytesSync(), allowMalformed: true);
    }
  }
  return files;
}

String _b64u(List<int> b) => encodeUnpaddedBase64Url(b);

void main() {
  group('no secrets in lib/, tool/, test/', () {
    test('the detector flags what it must (and spares the marked fixture)', () {
      final fake43 = 'A' * 43;
      expect(_findings('lib/x.dart', "static const _secretSalt = 'x';"), isNotEmpty);
      expect(_findings('lib/x.dart', "const SALT = 'x';"), isNotEmpty);
      expect(_findings('lib/x.dart', '-----BEGIN PRIVATE KEY-----'), isNotEmpty);
      expect(_findings('lib/x.dart', '-----BEGIN EC PRIVATE KEY-----'), isNotEmpty);
      expect(_findings('lib/x.dart', "final privateKey = '$fake43';"), isNotEmpty);
      expect(_findings('lib/x.dart', '"seed": "$fake43"'), isNotEmpty);
      expect(_findings('lib/x.dart', "const seedHex = '${'ab' * 32}';"), isNotEmpty);
      expect(_findings('lib/x.dart', "final publicKey = '$fake43';"), isEmpty);
      expect(_findings('lib/x.dart', 'final salt = generateSalt();'), isEmpty);
      // the marker only helps the one golden fixture
      final marked = '{"marker": "$_marker", "test_only_seed_b64url": "$fake43"}';
      expect(_findings(_goldenPath, marked), isEmpty);
      expect(_findings('test/fixtures/other.json', marked), isNotEmpty);
      expect(_findings(_goldenPath, marked.replaceAll(_marker, 'X')), isNotEmpty);
      expect(
          _findings(_goldenPath, '{"marker": "$_marker", "x": "-----BEGIN PRIVATE KEY-----"}'),
          isNotEmpty,
          reason: 'the fixture is exempt from key literals only, not PEM');
    });

    test('lib/, tool/ and test/ are clean', () {
      final files = _readTree(['lib', 'tool', 'test']);
      expect(files.length, greaterThan(500), reason: 'the scan must see the tree');
      expect(files.containsKey(_goldenPath), isTrue);
      final problems = <String>[];
      files.forEach((rel, content) {
        if (rel == _self) return; // carries the patterns as text
        problems.addAll(_findings(rel, content));
      });
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('the golden fixture is TEST-ONLY and its seed lives nowhere else', () {
      final g = jsonDecode(File(_goldenPath).readAsStringSync())
          as Map<String, dynamic>;
      expect(g['marker'], _marker);
      expect(g['warning'], contains(_marker));
      final seed = g['test_only_seed_b64url'] as String;
      expect(seed.length, 43);
      final files = _readTree(['lib', 'tool', 'test']);
      final holders = files.entries
          .where((e) => e.value.contains(seed))
          .map((e) => e.key)
          .toList();
      expect(holders, [_goldenPath]);
    });
  });

  group('lib/core/fiscal_activation is pure and cannot sign', () {
    final files = _readTree(['lib/core/fiscal_activation'])
      ..removeWhere((k, _) => !k.endsWith('.dart'));

    test('the batch files exist', () {
      for (final name in [
        'fy_activation_code.dart',
        'fy_activation_keys.dart',
        'fy_activation_verifier.dart',
        'fy_issue_args.dart',
      ]) {
        expect(files.containsKey('lib/core/fiscal_activation/$name'), isTrue,
            reason: name);
      }
    });

    test('no dart:io, Flutter, drift or lib/data import', () {
      final bad = RegExp(
        r'''^\s*(import|export)\s+['"]([^'"]+)['"]''',
        multiLine: true,
      );
      final forbidden = <RegExp>[
        RegExp(r'^dart:(io|ui|html|isolate|ffi)$'),
        RegExp(r'^package:flutter(/|_)'),
        RegExp(r'^package:drift'),
        RegExp(r'^package:picpos_erp/data/'),
        RegExp(r'(^|/)data/'),
        RegExp(r'^package:picpos_erp/(services|presentation)/'),
      ];
      final problems = <String>[];
      files.forEach((rel, content) {
        for (final m in bad.allMatches(content)) {
          final target = m.group(2)!;
          if (forbidden.any((r) => r.hasMatch(target))) {
            problems.add('$rel imports $target');
          }
        }
      });
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('no signing or key generation code in the app library', () {
      final signing = RegExp(r'\.sign\(|newKeyPair|newKeyPairFromSeed|extractPrivateKey|SecretKey\(');
      final problems = <String>[];
      files.forEach((rel, content) {
        final lines = const LineSplitter().convert(content);
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].trimLeft().startsWith('//')) continue;
          if (signing.hasMatch(lines[i])) problems.add('$rel:${i + 1}');
        }
      });
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });

  group('two independent key pairs', () {
    late Map<String, dynamic> golden;
    late String testPub;
    late String licensePub;

    setUpAll(() {
      golden = jsonDecode(File(_goldenPath).readAsStringSync())
          as Map<String, dynamic>;
      testPub = golden['test_only_public_key_b64url'] as String;
      final src = File('lib/services/license_service.dart').readAsStringSync();
      final m = RegExp(r"_licensePublicKeyB64\s*=\s*'([A-Za-z0-9_\-]+)'")
          .firstMatch(src);
      expect(m, isNotNull, reason: 'license public key constant not found');
      licensePub = m!.group(1)!;
    });

    Map<String, dynamic> vector() =>
        (golden['vectors'] as List).cast<Map<String, dynamic>>().first;

    test('the three keys are pairwise different and the TEST-ONLY key is in no list',
        () {
      expect(testPub, isNot(licensePub));
      for (final v in kFyActivationPublicKeys.values) {
        expect(v, isNot(testPub));
        expect(v, isNot(licensePub));
      }
    });

    test('the TEST-ONLY public key belongs to the TEST-ONLY seed', () async {
      final seed = base64Url.decode(
          base64Url.normalize(golden['test_only_seed_b64url'] as String));
      final kp = await Ed25519().newKeyPairFromSeed(seed);
      expect(_b64u((await kp.extractPublicKey()).bytes), testPub);
    });

    test('control: the TEST-ONLY key does verify the golden code', () async {
      final v = vector();
      final r = await FyActivationVerifier({1: testPub, 2: testPub}).verify(
        v['code'] as String,
        machineId: v['machine_id'] as String,
        nowUtc: kFyHourEpoch
            .add(Duration(hours: (v['issued_at_hours'] as int) + 1)),
      );
      expect(r.isValid, isTrue, reason: '${r.rejection}');
    });

    test('the activation verifier does not accept the license key', () async {
      final v = vector();
      final r = await FyActivationVerifier({1: licensePub, 2: licensePub})
          .verify(
        v['code'] as String,
        machineId: v['machine_id'] as String,
        nowUtc: kFyHourEpoch
            .add(Duration(hours: (v['issued_at_hours'] as int) + 1)),
      );
      expect(r.rejection, FyActivationRejection.signature);
    });

    test('the license verifier does not accept the TEST-ONLY key', () async {
      final seed = base64Url.decode(
          base64Url.normalize(golden['test_only_seed_b64url'] as String));
      final alg = Ed25519();
      final kp = await alg.newKeyPairFromSeed(seed);
      final payload = utf8.encode(jsonEncode({
        'v': 2,
        'machineId': 'MACHINE-A',
        'issuedAt': '2026-01-01T00:00:00.000Z',
      }));
      final sig = (await alg.sign(payload, keyPair: kp)).bytes;
      final token =
          'PP2-${encodeUnpaddedBase64Url(payload)}.${encodeUnpaddedBase64Url(sig)}';

      // the token is well-formed: its own key accepts it ...
      expect(await LicenseVerifier(testPub).verify(token, 'MACHINE-A'), isTrue);
      // ... but the verifier built on the real license key never does.
      expect(await LicenseVerifier(licensePub).verify(token, 'MACHINE-A'),
          isFalse);
    });

    test('an activation message signed by a key is not a license for that key',
        () async {
      final seed = base64Url.decode(
          base64Url.normalize(golden['test_only_seed_b64url'] as String));
      final alg = Ed25519();
      final kp = await alg.newKeyPairFromSeed(seed);
      final v = vector();
      final p = FyActivationPayload.fromBytes(
          List<int>.generate(18, (i) => int.parse((v['payload_hex'] as String).substring(i * 2, i * 2 + 2), radix: 16)));
      final message = signedMessage(p);
      final sig = (await alg.sign(message, keyPair: kp)).bytes;
      final token =
          'PP2-${encodeUnpaddedBase64Url(message)}.${encodeUnpaddedBase64Url(sig)}';
      expect(await LicenseVerifier(testPub).verify(token, v['machine_id'] as String),
          isFalse);
    });
  });
}
