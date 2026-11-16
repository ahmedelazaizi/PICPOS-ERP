import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show CameraUnavailableException;

import '../l10n/strings.dart';
import 'scanner_resume_retry.dart';

// What the page pops when the camera cannot be used; mapped to a
// [CameraUnavailableException] so the caller keeps its manual entry.
const _deniedMarker = '\u0000camera_denied';
const _unavailableMarker = '\u0000camera_unavailable';

/// Opens the camera (QR only) and returns the first QR read, verbatim, or null
/// if cancelled. Throws [CameraUnavailableException] when the permission is
/// denied or there is no camera, so the screen can point to manual entry.
/// Replaced by a fake in tests/emulators without a camera.
Future<String?> scanPairingQr(BuildContext context) async {
  final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const PairingScanPage()));
  if (raw == _deniedMarker) throw const CameraUnavailableException(permissionDenied: true);
  if (raw == _unavailableMarker) throw const CameraUnavailableException();
  return raw;
}

class PairingScanPage extends StatefulWidget {
  const PairingScanPage({super.key});
  @override
  State<PairingScanPage> createState() => _PairingScanPageState();
}

class _PairingScanPageState extends State<PairingScanPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;
  late final ScannerResumeRetry _retry = ScannerResumeRetry.forController(_controller);

  @override
  void initState() {
    super.initState();
    _retry.attach();
  }

  @override
  void dispose() {
    _retry.detach();
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (raw == null || raw.isEmpty) return;
    _done = true;
    Navigator.of(context).pop(raw);
  }

  Widget _error(BuildContext context, MobileScannerException error) {
    final s = S.of(context);
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(s.t(denied ? 'pairCameraDenied' : 'pairCameraUnavailable'), textAlign: TextAlign.center, key: const Key('scan.error')),
          const SizedBox(height: 16),
          OutlinedButton(key: const Key('scan.retry'), onPressed: () => unawaited(_retry.retry()), child: Text(s.t('scanRetry'))),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('scan.manual'),
            onPressed: () => Navigator.of(context).pop(denied ? _deniedMarker : _unavailableMarker),
            child: Text(s.t('enterManually')),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('scanQr'))),
      body: Stack(children: [
        MobileScanner(controller: _controller, onDetect: _onDetect, errorBuilder: (context, error) => _error(context, error)),
        Positioned(
          left: 24,
          right: 24,
          bottom: 24,
          child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.t('cancel'))),
        ),
      ]),
    );
  }
}
