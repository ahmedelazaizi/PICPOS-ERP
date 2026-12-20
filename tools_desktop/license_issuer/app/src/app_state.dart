// App settings (paths only, never key content), file dialogs and the shared
// controller used by the three screens.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'issuer_service.dart';

/// Local settings. Only file PATHS and one flag; the private key's content is
/// never stored.
class IssuerSettings {
  const IssuerSettings({
    this.privateKeyPath = '',
    this.ledgerPath = '',
    this.confirmBeforeIssue = true,
  });

  final String privateKeyPath;

  /// Empty = the default ledger beside the private key file.
  final String ledgerPath;
  final bool confirmBeforeIssue;

  IssuerSettings copyWith({
    String? privateKeyPath,
    String? ledgerPath,
    bool? confirmBeforeIssue,
  }) =>
      IssuerSettings(
        privateKeyPath: privateKeyPath ?? this.privateKeyPath,
        ledgerPath: ledgerPath ?? this.ledgerPath,
        confirmBeforeIssue: confirmBeforeIssue ?? this.confirmBeforeIssue,
      );
}

abstract class SettingsStore {
  Future<IssuerSettings> load();
  Future<void> save(IssuerSettings settings);
}

/// Stored by shared_preferences in the user's %APPDATA% profile.
class PrefsSettingsStore implements SettingsStore {
  static const _kKey = 'private_key_path';
  static const _kLedger = 'ledger_path';
  static const _kConfirm = 'confirm_before_issue';

  @override
  Future<IssuerSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return IssuerSettings(
      privateKeyPath: prefs.getString(_kKey) ?? '',
      ledgerPath: prefs.getString(_kLedger) ?? '',
      confirmBeforeIssue: prefs.getBool(_kConfirm) ?? true,
    );
  }

  @override
  Future<void> save(IssuerSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kKey, settings.privateKeyPath);
    await prefs.setString(_kLedger, settings.ledgerPath);
    await prefs.setBool(_kConfirm, settings.confirmBeforeIssue);
  }
}

/// Platform file dialogs (replaceable in tests).
abstract class FileDialogs {
  Future<String?> pickPrivateKeyFile();
  Future<String?> pickLedgerFile();
  Future<String?> chooseLicenseSavePath();
}

class PlatformFileDialogs implements FileDialogs {
  @override
  Future<String?> pickPrivateKeyFile() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'اختر ملف المفتاح الخاص',
      lockParentWindow: true,
    );
    return result?.files.single.path;
  }

  @override
  Future<String?> pickLedgerFile() => FilePicker.saveFile(
        dialogTitle: 'اختر ملف سجل التراخيص',
        fileName: 'issued_licenses.csv',
        lockParentWindow: true,
      );

  @override
  Future<String?> chooseLicenseSavePath() => FilePicker.saveFile(
        dialogTitle: 'حفظ الترخيص',
        fileName: 'license.txt',
        lockParentWindow: true,
      );
}

class IssuerController extends ChangeNotifier {
  IssuerController({
    required SettingsStore store,
    required this.dialogs,
    IssuerService? service,
    bool Function(String path)? fileExists,
  })  : _store = store,
        _fileExists = fileExists ?? _diskFileExists,
        service = service ?? IssuerService();

  /// Default private-key location offered as a suggestion (never auto-used).
  static const suggestedKeyPath = r'D:\PICPOS-keys\license_private_key.txt';

  static bool _diskFileExists(String path) => File(path).existsSync();

  final bool Function(String path) _fileExists;

  /// True when the suggested key file exists. Existence only: the file is
  /// never opened, read or displayed.
  bool get suggestedKeyExists => _fileExists(suggestedKeyPath);

  final SettingsStore _store;
  final FileDialogs dialogs;
  final IssuerService service;

  IssuerSettings _settings = const IssuerSettings();
  bool _loaded = false;

  IssuerSettings get settings => _settings;
  bool get loaded => _loaded;

  Future<void> load() async {
    _settings = await _store.load();
    _loaded = true;
    notifyListeners();
  }

  /// Null when neither a key path nor a ledger path is known.
  String? get ledgerPath {
    final key = _settings.privateKeyPath.trim();
    final ledger = _settings.ledgerPath.trim();
    if (key.isEmpty && ledger.isEmpty) return null;
    return effectiveLedgerPath(
      key.isEmpty ? ledger : key,
      override: ledger.isEmpty ? null : ledger,
    );
  }

  /// Arabic error text, or null when [path] may be used as the ledger.
  String? validateLedgerPath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return null;
    if (isLedgerPathInsideRepo(trimmed)) {
      return messageFor(IssueFailure.ledgerInsideRepo);
    }
    return null;
  }

  /// Saves paths + flag. Returns an Arabic error text, or null on success.
  Future<String?> saveSettings(IssuerSettings next) async {
    final error = validateLedgerPath(next.ledgerPath);
    if (error != null) return error;
    final cleaned = next.copyWith(
      privateKeyPath: next.privateKeyPath.trim(),
      ledgerPath: next.ledgerPath.trim(),
    );
    try {
      await _store.save(cleaned);
    } on Object {
      return 'تعذّر حفظ الإعدادات.';
    }
    _settings = cleaned;
    notifyListeners();
    return null;
  }

  Future<IssueOutcome> issue({
    required String machineId,
    required IssueEdition? edition,
    required String reference,
    required List<String> modules,
  }) =>
      service.issue(IssueRequest(
        privateKeyPath: _settings.privateKeyPath,
        machineId: machineId,
        edition: edition,
        reference: reference,
        modules: modules,
        ledgerPath: _settings.ledgerPath,
      ));

  /// Writes [text] to a path the user chooses. Returns the path, or null when
  /// the dialog was cancelled. Throws on I/O failure.
  Future<String?> saveLicenseFile(String text) async {
    final path = await dialogs.chooseLicenseSavePath();
    if (path == null || path.isEmpty) return null;
    await File(path).writeAsString(text, flush: true);
    return path;
  }
}
