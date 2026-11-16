import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Formats read at the sale counter (retail 1D codes + QR). Pairing keeps its
/// own QR-only scanner in camera_scan_view.dart.
const productBarcodeFormats = <BarcodeFormat>[
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code128,
  BarcodeFormat.code39,
  BarcodeFormat.itf14,
  BarcodeFormat.qrCode,
];

enum ScanProblem { permissionDenied, unavailable }

/// What the product scanner page needs from a camera. The page never touches
/// `mobile_scanner` directly, so tests inject a fake feed.
abstract class ProductScanFeed {
  /// Raw values, one event per detection (the same code may repeat).
  Stream<String> get codes;
  ValueListenable<ScanProblem?> get problem;
  ValueListenable<bool> get torchOn;
  Future<void> toggleTorch();
  Widget buildPreview(BuildContext context);
  void dispose();
}

/// A feed that can restart its camera after a problem (permission granted in the
/// system settings, camera freed by another app). The page calls [retry] on app
/// resume and from its «Try again» button while a [ProductScanFeed.problem] shows
/// (DEFECT-079). Feeds without it simply keep their problem state.
abstract interface class RetryableScanFeed {
  Future<void> retry();
}

typedef ProductScanFeedFactory = ProductScanFeed Function();

ProductScanFeed createCameraScanFeed() => MobileScannerFeed();

/// Production feed on `mobile_scanner` (bundled ML Kit, works offline).
class MobileScannerFeed implements ProductScanFeed, RetryableScanFeed {
  MobileScannerFeed()
    : _controller = MobileScannerController(
        formats: productBarcodeFormats,
        // Our own 1.2 s duplicate window decides what counts as a new scan.
        detectionSpeed: DetectionSpeed.normal,
        detectionTimeoutMs: 250,
      ) {
    _controller.addListener(_sync);
  }

  final MobileScannerController _controller;
  final _problem = ValueNotifier<ScanProblem?>(null);
  final _torch = ValueNotifier<bool>(false);

  void _sync() {
    final error = _controller.value.error;
    _problem.value = error == null
        ? null
        : error.errorCode == MobileScannerErrorCode.permissionDenied
        ? ScanProblem.permissionDenied
        : ScanProblem.unavailable;
    _torch.value = _controller.value.torchState == TorchState.on;
  }

  @override
  Stream<String> get codes => _controller.barcodes.expand(
    (capture) => capture.barcodes.map((b) => b.rawValue).whereType<String>(),
  );

  @override
  ValueListenable<ScanProblem?> get problem => _problem;

  @override
  ValueListenable<bool> get torchOn => _torch;

  /// Starts the camera again; a still-denied / missing camera keeps the problem
  /// (the controller state is re-read by [_sync]).
  @override
  Future<void> retry() async {
    try {
      await _controller.start();
    } on MobileScannerException {
      // Still denied or unavailable, or a start is already running.
    }
  }

  @override
  Future<void> toggleTorch() => _controller.toggleTorch();

  @override
  Widget buildPreview(BuildContext context) => MobileScanner(
    controller: _controller,
    errorBuilder: (context, error) => const SizedBox.shrink(),
  );

  @override
  void dispose() {
    _controller.removeListener(_sync);
    _controller.dispose();
    _problem.dispose();
    _torch.dispose();
  }
}

/// Opens this app's page in the Android settings (camera permission denied).
/// Native side: MainActivity.kt, channel `picpos/app_settings`.
Future<bool> openAppSettings() async {
  try {
    return await const MethodChannel('picpos/app_settings')
            .invokeMethod<bool>('open') ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}
