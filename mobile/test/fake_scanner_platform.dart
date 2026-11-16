import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// A camera plugin stand-in under the real `MobileScannerController`: tests
/// decide whether `start()` succeeds, is denied, or has no camera.
class FakeScannerPlatform extends MobileScannerPlatform {
  MobileScannerErrorCode? failWith;
  Completer<void>? holdStart;
  int startCalls = 0;
  int stopCalls = 0;
  final _barcodes = StreamController<BarcodeCapture?>.broadcast();
  final _torch = StreamController<TorchState>.broadcast();
  final _zoom = StreamController<double>.broadcast();

  @override
  Stream<BarcodeCapture?> get barcodesStream => _barcodes.stream;
  @override
  Stream<TorchState> get torchStateStream => _torch.stream;
  @override
  Stream<double> get zoomScaleStateStream => _zoom.stream;

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    startCalls++;
    final hold = holdStart;
    if (hold != null) await hold.future;
    final code = failWith;
    if (code != null) throw MobileScannerException(errorCode: code);
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(640, 480),
      numberOfCameras: 1,
    );
  }

  @override
  Future<void> stop() async => stopCalls++;
  @override
  Future<void> pause() async {}
  @override
  Future<void> updateScanWindow(Rect? window) async {}
  @override
  Future<void> toggleTorch() async {}
  @override
  Future<void> dispose() async {}

  @override
  Widget buildCameraView() => const ColoredBox(
    key: Key('fake.camera'),
    color: Color(0xFF202020), // dark-ok: test camera stand-in
    child: SizedBox.expand(),
  );
}

/// Installs a [FakeScannerPlatform] for one test and restores the real one.
FakeScannerPlatform installFakeScanner() {
  final previous = MobileScannerPlatform.instance;
  final fake = FakeScannerPlatform();
  MobileScannerPlatform.instance = fake;
  addTearDown(() => MobileScannerPlatform.instance = previous);
  return fake;
}

/// The app goes to the background and comes back (the user granted the camera
/// in the system settings), through the transitions Flutter allows.
void backgroundThenResume(WidgetTester tester) {
  for (final s in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}