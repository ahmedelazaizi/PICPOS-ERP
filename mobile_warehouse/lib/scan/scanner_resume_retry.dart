import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Restarts a scanner camera that stopped on an error (DEFECT-079).
///
/// `mobile_scanner` skips its own restart on resume while the permission is
/// denied, and its error state is never re-read, so after the user grants the
/// camera in the system settings and comes back, the denial would stay on screen
/// for good. This observer calls [restart] when the app is resumed (and on an
/// explicit [retry], e.g. a "Try again" button) only while [hasError] says the
/// camera is in an error state, never twice at the same time.
class ScannerResumeRetry with WidgetsBindingObserver {
  ScannerResumeRetry({required this.hasError, required this.restart});

  /// Starts a restart for a real [MobileScannerController].
  factory ScannerResumeRetry.forController(MobileScannerController controller) => ScannerResumeRetry(
    hasError: () => controller.value.error != null && !controller.value.isRunning,
    restart: () async {
      try {
        await controller.start();
      } on MobileScannerException {
        // Still denied / no camera / already starting: the controller state keeps
        // the error and the overlay stays; nothing else to do.
      }
    },
  );

  final bool Function() hasError;
  final Future<void> Function() restart;
  bool _busy = false;
  bool _attached = false;

  bool get busy => _busy;

  void attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(retry());
  }

  /// Restarts the camera if it is in an error state and no restart is already
  /// running. Returns whether a restart was made.
  Future<bool> retry() async {
    if (_busy || !hasError()) return false;
    _busy = true;
    try {
      await restart();
    } catch (_) {
      // A failed restart leaves the error state as it was.
    } finally {
      _busy = false;
    }
    return true;
  }
}