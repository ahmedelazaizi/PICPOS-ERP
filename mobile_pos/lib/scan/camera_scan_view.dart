import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show CameraUnavailableException;
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import 'scanner_resume_retry.dart';

// What the page pops when the camera cannot be used; mapped to a
// [CameraUnavailableException] so the caller keeps its manual entry.
const _deniedMarker = '\u0000camera_denied';
const _unavailableMarker = '\u0000camera_unavailable';

/// Opens the camera and returns the first QR read (the pairing JSON, kept
/// verbatim), or null if cancelled. Throws [CameraUnavailableException] when
/// the permission is denied or there is no camera, so the screen can point to
/// manual entry. Replaced by a fake in tests/emulators without a camera.
Future<String?> scanWithCamera(BuildContext context, {bool qr = true}) async {
  final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const CameraScanPage()));
  if (raw == _deniedMarker) throw const CameraUnavailableException(permissionDenied: true);
  if (raw == _unavailableMarker) throw const CameraUnavailableException();
  return raw;
}

class CameraScanPage extends StatefulWidget {
  const CameraScanPage({super.key});

  @override
  State<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<CameraScanPage> {
  final MobileScannerController _controller = MobileScannerController(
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
    final t = S.of(context);
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(PicPosSpacing.lg),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(t(denied ? 'cameraDenied' : 'cameraUnavailable'), textAlign: TextAlign.center, key: const Key('scan.error')),
          const SizedBox(height: PicPosSpacing.md),
          OutlinedButton(key: const Key('scan.retry'), onPressed: () => unawaited(_retry.retry()), child: Text(t('scanRetry'))),
          const SizedBox(height: PicPosSpacing.sm),
          FilledButton(
            key: const Key('scan.manual'),
            onPressed: () => Navigator.of(context).pop(denied ? _deniedMarker : _unavailableMarker),
            child: Text(t('enterManually')),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t('scanQr'))),
      body: Stack(children: [
        MobileScanner(controller: _controller, onDetect: _onDetect, errorBuilder: (context, error) => _error(context, error)),
        Positioned(
          left: PicPosSpacing.lg,
          right: PicPosSpacing.lg,
          bottom: PicPosSpacing.lg,
          child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('cancel'))),
        ),
      ]),
    );
  }
}
