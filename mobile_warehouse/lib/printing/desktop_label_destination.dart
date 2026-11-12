import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../session/wh_session.dart';

class DesktopLabelDestination extends ChangeNotifier {
  DesktopLabelDestination(this.session);
  final WhSession session;
  bool _selected = false;
  String? _scopeKey;
  bool get selected => _scopeKey == _storeKey && _selected;
  int? printerId;
  String? printerName;
  M1PrintersResult? printers;
  String? error;
  bool loading = false;
  String? _pendingKey;
  String? _pendingRequest;

  String get _storeKey =>
      'wh.label.destination.${session.serverUrl}.${session.branchId}';

  Future<void> restore() async {
    final raw = await session.secrets.read(_storeKey);
    if (raw == null) return;
    final saved = (jsonDecode(raw) as Map).cast<String, Object?>();
    _scopeKey = _storeKey;
    _selected = saved['desktop'] == true;
    printerId = (saved['printerId'] as num?)?.toInt();
    printerName = saved['printerName'] as String?;
  }

  Future<void> choose({required bool desktop, int? id, String? name}) async {
    await session.secrets.write(
      _storeKey,
      jsonEncode({'desktop': desktop, 'printerId': id, 'printerName': name}),
    );
    _scopeKey = _storeKey;
    _selected = desktop;
    printerId = id;
    printerName = name;
    notifyListeners();
  }

  Future<void> refresh() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      printers = await session.client!.listPrinters();
    } on ApiError catch (e) {
      error = e.code;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> print(WhLabelData label, int copies) async {
    final key = '${label.kind}|${label.barcode}|$copies|$printerId';
    // A network retry keeps its request id; an intentional next print gets a new one.
    if (_pendingKey != key) {
      _pendingKey = key;
      _pendingRequest = DateTime.now().microsecondsSinceEpoch.toString();
    }
    final client = session.client;
    if (client == null) {
      throw const ApiError(kind: ApiErrorKind.network, code: 'network');
    }
    await client.printLabel(
      kind: label.kind,
      ref: label.barcode,
      copies: copies,
      printerId: printerId,
      requestId: _pendingRequest!,
    );
    _pendingKey = null;
    _pendingRequest = null;
  }
}
