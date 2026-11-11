import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart'
    show
        MemorySecretStore,
        PrinterDevice,
        PrinterException,
        PrinterTransport,
        Receipt,
        ReceiptRasterizer,
        SecretStore,
        rasterizeReceipt;

import 'print_destination.dart';

/// What happened to one receipt print.
class PosPrintResult {
  const PosPrintResult._(this.status, {this.code, this.serverMessage, this.printerName, this.duplicate = false});

  /// The phone's print / share sheet must be opened (destination = PDF).
  const PosPrintResult.useSheet() : this._(PosPrintStatus.useSheet);

  const PosPrintResult.printed(String printerName, {bool duplicate = false})
    : this._(PosPrintStatus.printed, printerName: printerName, duplicate: duplicate);

  const PosPrintResult.failed(String code, {String? serverMessage})
    : this._(PosPrintStatus.failed, code: code, serverMessage: serverMessage);

  final PosPrintStatus status;

  /// Stable error code for `PrintStrings.errorText`.
  final String? code;

  /// The desktop's own plain-language reason (Arabic), when it gave one.
  final String? serverMessage;
  final String? printerName;
  final bool duplicate;
}

enum PosPrintStatus { useSheet, printed, failed }

/// The Cashier phone's printing: remembers the chosen destination, lists the
/// desktop printers (and the point of sale this phone is bound to) and prints
/// a receipt on a desktop printer through the desktop's print route, or on a
/// paired Bluetooth printer.
class PosPrinting extends ChangeNotifier {
  PosPrinting({
    SecretStore? secrets,
    this.posApi,
    this.bluetooth,
    ReceiptRasterizer? rasterizer,
  }) : secrets = secrets ?? MemorySecretStore(),
       _rasterize = rasterizer ?? ((r, w) => rasterizeReceipt(r, w));

  static const _kDestination = 'pos.print.destination';

  final SecretStore secrets;

  /// The signed-in cashier's client; null while signed out / in previews.
  final M1PosApiClient? Function()? posApi;

  /// Bluetooth link; null = this build has no Bluetooth printing.
  final PrinterTransport? bluetooth;
  final ReceiptRasterizer _rasterize;

  PrintDestination destination = const PrintDestination.pdf();

  /// Last list of desktop printers (null until loaded) and why it failed.
  M1PrintersResult? desktop;
  String? desktopErrorCode;
  bool loadingDesktop = false;

  /// The point of sale this phone is bound to (from the desktop's answer).
  String? get terminalName => desktop?.terminalName;
  bool get bluetoothAvailable => bluetooth != null;
  bool get canUseDesktop => posApi?.call() != null;

  /// A retry of the SAME failed network attempt keeps its request id, so a
  /// lost answer never makes the desktop print twice.
  final Map<String, String> _pendingRequests = {};

  Future<void> load() async {
    try {
      final raw = await secrets.read(_kDestination);
      if (raw != null) {
        destination = PrintDestination.fromJson(
          (jsonDecode(raw) as Map).cast<String, Object?>(),
        );
      }
    } on Object catch (e) {
      debugPrint('Print destination not restored: $e');
    }
    notifyListeners();
  }

  Future<void> setDestination(PrintDestination value) async {
    destination = value;
    notifyListeners();
    await secrets.write(_kDestination, jsonEncode(value.toJson()));
  }

  /// Loads the desktop's printers; the error code is kept for the settings UI.
  Future<M1PrintersResult?> refreshDesktop() async {
    final api = posApi?.call();
    if (api == null) {
      desktopErrorCode = 'unauthorized';
      notifyListeners();
      return null;
    }
    loadingDesktop = true;
    desktopErrorCode = null;
    notifyListeners();
    try {
      desktop = await api.listPrinters();
    } on M1PosApiError catch (e) {
      desktopErrorCode = e.code;
    } on Object catch (e) {
      debugPrint('Desktop printers not loaded: $e');
      desktopErrorCode = 'network';
    } finally {
      loadingDesktop = false;
      notifyListeners();
    }
    return desktop;
  }

  /// Paired Bluetooth printers; throws [PrinterException].
  Future<List<PrinterDevice>> pairedBluetooth() async {
    final transport = bluetooth;
    if (transport == null) throw PrinterException('noPrinter');
    return transport.pairedDevices();
  }

  /// Prints the saved receipt [invoiceNumber] on the chosen destination.
  /// [bluetoothReceipt] builds the thermal layout (only called for Bluetooth).
  /// Never throws: the outcome says what to tell the cashier.
  Future<PosPrintResult> printReceipt({
    required String invoiceNumber,
    required Receipt Function() bluetoothReceipt,
  }) async {
    final target = destination;
    switch (target.kind) {
      case PrintDestinationKind.pdf:
        return const PosPrintResult.useSheet();
      case PrintDestinationKind.desktop:
        return _printOnDesktop(invoiceNumber, target);
      case PrintDestinationKind.bluetooth:
        return _printOnBluetooth(target, bluetoothReceipt);
    }
  }

  Future<PosPrintResult> _printOnDesktop(
    String invoiceNumber,
    PrintDestination target,
  ) async {
    final api = posApi?.call();
    if (api == null) return const PosPrintResult.failed('unauthorized');
    final slot = '$invoiceNumber|${target.printerId}';
    final requestId = _pendingRequests[slot] ??= api.newIdempotencyKey();
    try {
      final result = await api.printReceipt(
        invoiceNumber: invoiceNumber,
        printerId: target.printerId,
        requestId: requestId,
      );
      _pendingRequests.remove(slot);
      return PosPrintResult.printed(result.printerName, duplicate: result.duplicate);
    } on M1PosApiError catch (e) {
      // A definitive answer ends the attempt; a lost one may be retried as is.
      if (!e.error.transportFailure) _pendingRequests.remove(slot);
      return PosPrintResult.failed(e.code, serverMessage: e.error.message);
    } on Object catch (e) {
      debugPrint('Desktop print failed: $e');
      return const PosPrintResult.failed('network');
    }
  }

  Future<PosPrintResult> _printOnBluetooth(
    PrintDestination target,
    Receipt Function() build,
  ) async {
    final transport = bluetooth;
    if (transport == null || !target.hasBluetoothPrinter) {
      return const PosPrintResult.failed('noPrinter');
    }
    try {
      final bytes = await _rasterize(build(), target.paper);
      await transport
          .send(target.address!, bytes)
          .timeout(const Duration(seconds: 25));
      return PosPrintResult.printed(target.deviceName ?? target.address!);
    } on PrinterException catch (e) {
      return PosPrintResult.failed(e.code);
    } on TimeoutException {
      return const PosPrintResult.failed('timeout');
    } on Object catch (e) {
      debugPrint('Bluetooth print failed: $e');
      return const PosPrintResult.failed('renderFailed');
    }
  }
}
