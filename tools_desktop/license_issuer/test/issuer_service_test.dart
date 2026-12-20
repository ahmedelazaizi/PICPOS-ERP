import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/edition/license_payload.dart';
import 'package:picpos_erp/core/utils/license_encoding.dart';

import '../app/src/issuer_service.dart';
import '../app/src/ledger_reader.dart';
import '../../../tool/license/issue_license_support.dart';
import 'support.dart';

const _machine = '0123456789ABCDEF';

IssueRequest _req(String key,
        {String machine = _machine,
        IssueEdition? edition = IssueEdition.full,
        String reference = 'شركة النور - عقد 14',
        List<String> modules = const [],
        String? ledger}) =>
    IssueRequest(
      privateKeyPath: key,
      machineId: machine,
      edition: edition,
      reference: reference,
      modules: modules,
      ledgerPath: ledger,
    );

void main() {
  late Directory dir;
  late String keyPath;

  setUp(() async {
    dir = makeTempDir('svc');
    keyPath = await writeTempPrivateKey(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  final fixedNow = DateTime.utc(2026, 3, 4, 5, 6, 7, 123);

  group('byte parity with the existing issuer', () {
    test('service output equals an independent recomputation', () async {
      for (final edition in IssueEdition.values) {
        final ledger = p.join(dir.path, 'l_${edition.wire}.csv');
        final out = await IssuerService(now: () => fixedNow).issue(_req(
          keyPath,
          edition: edition,
          modules: ['alpha', 'beta_2'],
          ledger: ledger,
        ));
        expect(out.ok, isTrue, reason: out.message);

        final seed = base64Url.decode(
            File(keyPath).readAsStringSync().trim().padRight(44, '='));
        final algorithm = Ed25519();
        final pair = await algorithm.newKeyPairFromSeed(seed);
        final payload = utf8.encode(jsonEncode(buildLicensePayload(
          machineId: _machine,
          issuedAt: fixedNow.toIso8601String(),
          edition: edition.wire,
          modules: ['alpha', 'beta_2'],
          licenseId: 'شركة النور - عقد 14',
        )));
        final sig = await algorithm.sign(payload, keyPair: pair);
        final expected =
            'PP2-${encodeUnpaddedBase64Url(payload)}.${encodeUnpaddedBase64Url(sig.bytes)}';
        expect(utf8.encode(out.license!), utf8.encode(expected));
      }
    });

    test('service output equals the command line issuer for the same inputs',
        () async {
      final root = Directory(p.join(Directory.current.path, '..', '..'))
          .absolute
          .path;
      final flutterRoot = Platform.environment['FLUTTER_ROOT'];
      final dart = flutterRoot == null
          ? 'dart'
          : p.join(flutterRoot, 'bin', Platform.isWindows ? 'dart.bat' : 'dart');
      final cliLedger = p.join(dir.path, 'cli_ledger.csv');
      final run = await Process.run(
        dart,
        [
          'run',
          'tool/license/issue_license.dart',
          keyPath,
          _machine,
          '--edition=lite',
          '--modules=alpha,beta',
          '--license-id=ref-1',
          '--ledger=$cliLedger',
        ],
        workingDirectory: p.normalize(root),
        runInShell: true,
      );
      expect(run.exitCode, 0, reason: 'CLI exit code');
      final cliLicense = RegExp(r'PP2-[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+')
          .allMatches(run.stdout as String)
          .single
          .group(0)!;
      expect(cliLicense, startsWith('PP2-'));

      // The CLI stamps "now"; reuse the very same instant for the service.
      final payloadPart = cliLicense.substring(4).split('.').first;
      final decoded = jsonDecode(utf8.decode(
              base64Url.decode(payloadPart.padRight((payloadPart.length + 3) ~/ 4 * 4, '='))))
          as Map<String, dynamic>;
      final issuedAt = DateTime.parse(decoded['issuedAt'] as String);

      final out = await IssuerService(now: () => issuedAt).issue(_req(
        keyPath,
        edition: IssueEdition.lite,
        reference: 'ref-1',
        modules: ['alpha', 'beta'],
        ledger: p.join(dir.path, 'svc_ledger.csv'),
      ));
      expect(out.ok, isTrue, reason: out.message);
      expect(utf8.encode(out.license!), utf8.encode(cliLicense));
      // Same ledger fingerprint as the CLI wrote.
      final cliRow = File(cliLedger).readAsLinesSync().last;
      final svcRow =
          File(p.join(dir.path, 'svc_ledger.csv')).readAsLinesSync().last;
      expect(svcRow, cliRow);
    }, timeout: const Timeout(Duration(minutes: 10)));
  });

  group('input validation', () {
    test('rejects a machine id with a wrong format', () async {
      var calls = 0;
      final svc = IssuerService(runner: (a, io) async {
        calls++;
        return 0;
      });
      for (final bad in ['', 'ABC', '0123456789ABCDEG', '0123456789ABCDEF0']) {
        final out = await svc.issue(_req(keyPath, machine: bad));
        expect(out.ok, isFalse, reason: 'machine "$bad"');
        expect(out.failure, IssueFailure.badMachineId);
      }
      expect(calls, 0);
    });

    test('machine id is cleaned: spaces, dashes, lower case', () async {
      final ledger = p.join(dir.path, 'l.csv');
      final out = await IssuerService(now: () => fixedNow).issue(
          _req(keyPath, machine: '0123-4567 89ab-cdef', ledger: ledger));
      expect(out.ok, isTrue, reason: out.message);
      expect(File(ledger).readAsStringSync(), contains(',$_machine,'));
      expect(isValidMachineId('0123-4567 89ab-cdef'), isTrue);
      expect(isValidMachineId('zzzz'), isFalse);
    });

    test('rejects a module tag with a wrong format', () async {
      final svc = IssuerService(runner: (a, io) async => 0);
      final bad = [
        ['Alpha'],
        ['1abc'],
        ['a-b'],
        ['a b'],
        ['a' * 33],
        ['dup', 'dup'],
        [''],
      ];
      for (final modules in bad) {
        final out = await svc.issue(_req(keyPath, modules: modules));
        expect(out.failure, IssueFailure.badModule, reason: '$modules');
      }
      expect(isValidModuleTag('a' * 32), isTrue);
      expect(isValidModuleTag('ok_1'), isTrue);
      expect(isValidModuleTag('_x'), isFalse);
    });

    test('requires an edition and a reference', () async {
      final svc = IssuerService(runner: (a, io) async => 0);
      expect((await svc.issue(_req(keyPath, edition: null))).ok, isFalse);
      expect((await svc.issue(_req(keyPath, reference: '  '))).failure,
          IssueFailure.badReference);
      expect((await svc.issue(_req(keyPath, reference: 'x' * 65))).failure,
          IssueFailure.badReference);
    });
  });

  group('key and ledger handling', () {
    test('a ledger path inside a git repository is refused', () async {
      final repo = Directory(p.join(dir.path, 'fake_repo'))..createSync();
      Directory(p.join(repo.path, '.git')).createSync();
      final ledger = p.join(repo.path, 'sub', 'issued.csv');
      final svc = IssuerService(now: () => fixedNow);
      final out = await svc.issue(_req(keyPath, ledger: ledger));
      expect(out.ok, isFalse);
      expect(out.failure, IssueFailure.ledgerInsideRepo);
      expect(File(ledger).existsSync(), isFalse);
      expect(isLedgerPathInsideRepo(ledger), isTrue);
      expect(isLedgerPathInsideRepo(p.join(dir.path, 'ok.csv')), isFalse);
    });

    test('ledger write failure means no key', () async {
      // A directory where the ledger file should be makes the append fail.
      final ledger = p.join(dir.path, 'ledger_is_a_dir');
      Directory(ledger).createSync();
      final out = await IssuerService(now: () => fixedNow)
          .issue(_req(keyPath, ledger: ledger));
      expect(out.ok, isFalse);
      expect(out.license, isNull);
      expect(out.failure, IssueFailure.ledgerWriteFailed);
    });

    test('a licence emitted before its ledger row is refused', () async {
      final ledger = p.join(dir.path, 'late.csv');
      const fake = 'PP2-fakepayload.fakesig';
      final svc = IssuerService(runner: (args, io) async {
        io.out(fake); // output FIRST ...
        appendLedgerRow(
          ledger,
          ledgerRow(
            issuedAtUtc: fixedNow,
            edition: 'full',
            machineId: _machine,
            licenseId: 'x',
            fingerprint: licenseFingerprint(fake),
          ),
        ); // ... ledger afterwards
        return 0;
      });
      final out = await svc.issue(_req(keyPath, ledger: ledger));
      expect(out.ok, isFalse);
      expect(out.license, isNull);
    });

    test('the ledger row exists with the fingerprint and never the key',
        () async {
      final ledger = p.join(dir.path, 'ok.csv');
      final out = await IssuerService(now: () => fixedNow)
          .issue(_req(keyPath, ledger: ledger));
      expect(out.ok, isTrue);
      final text = File(ledger).readAsStringSync();
      expect(text, contains(licenseFingerprint(out.license!)));
      expect(text, isNot(contains(out.license!)));
      expect(text, isNot(contains(File(keyPath).readAsStringSync().trim())));
      final read = readLedger(ledger);
      expect(read.entries, hasLength(1));
      expect(read.entries.single.machineId, _machine);
      expect(read.entries.single.edition, 'full');
    });

    test('a corrupt or missing key gives a clear Arabic message', () async {
      final bad = p.join(dir.path, 'bad.txt');
      File(bad).writeAsStringSync('this is !! not a key');
      final short = p.join(dir.path, 'short.txt');
      File(short).writeAsStringSync('QUJDRA');
      final ledger = p.join(dir.path, 'l.csv');
      for (final path in [bad, short]) {
        final out = await IssuerService(now: () => fixedNow)
            .issue(_req(path, ledger: ledger));
        expect(out.failure, IssueFailure.keyCorrupt, reason: path);
        expect(out.message, contains('المفتاح'));
        expect(out.message, isNot(contains('this is')));
      }
      expect(File(ledger).existsSync(), isFalse);
      final missing = await IssuerService()
          .issue(_req(p.join(dir.path, 'nope.txt'), ledger: ledger));
      expect(missing.failure, IssueFailure.keyMissing);
      final none = await IssuerService().issue(_req('  '));
      expect(none.failure, IssueFailure.noKeyPath);
    });

    test('csv fields with commas and quotes survive the ledger round trip',
        () async {
      final ledger = p.join(dir.path, 'csv.csv');
      const ref = 'شركة "أ", فرع 2';
      final out = await IssuerService(now: () => fixedNow)
          .issue(_req(keyPath, reference: ref, ledger: ledger));
      expect(out.ok, isTrue, reason: out.message);
      expect(readLedger(ledger).entries.single.reference, ref);
    });
  });

  test('the app sources contain no network or analytics code', () {
    final pattern = RegExp(
        r'HttpClient|dart:html|package:http|Socket|WebSocket|Uri\.https?\(|https?://');
    final files = Directory('app')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(pattern.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('http:')));
    expect(pubspec, isNot(contains('firebase')));
    expect(pubspec, isNot(contains('sentry')));
  });
}
