// Shared helpers for the issuer tests: a throw-away key pair written the same
// way tool/license/generate_keypair.dart writes it, and fakes for the app's
// settings store and file dialogs.

import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/utils/license_encoding.dart';

import '../app/src/app_state.dart';

/// Same three steps as generate_keypair.dart: new Ed25519 key pair, extract the
/// 32-byte seed, write it as unpadded base64url. Returns the key file path.
Future<String> writeTempPrivateKey(Directory dir,
    {String name = 'private_key.txt'}) async {
  final keyPair = await Ed25519().newKeyPair();
  final privateKey = await keyPair.extract();
  final path = p.join(dir.path, name);
  await File(path).writeAsString(encodeUnpaddedBase64Url(privateKey.bytes));
  return path;
}

Directory makeTempDir(String label) =>
    Directory.systemTemp.createTempSync('issuer_test_${label}_');

class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([this.value = const IssuerSettings()]);
  IssuerSettings value;

  @override
  Future<IssuerSettings> load() async => value;

  @override
  Future<void> save(IssuerSettings settings) async => value = settings;
}

class FakeDialogs implements FileDialogs {
  String? keyPath;
  String? ledgerPath;
  String? savePath;

  @override
  Future<String?> chooseLicenseSavePath() async => savePath;

  @override
  Future<String?> pickLedgerFile() async => ledgerPath;

  @override
  Future<String?> pickPrivateKeyFile() async => keyPath;
}
