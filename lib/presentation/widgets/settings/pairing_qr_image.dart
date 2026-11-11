import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// The pairing QR of any app kind: black on white (a scanner needs the
/// contrast in dark mode too). Keeps [data] readable so tests can check which
/// payload a dialog shows.
class PairingQrImage extends StatelessWidget {
  const PairingQrImage({super.key, required this.data, this.size = 220});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        // A fixed box: QrImageView lays out with a LayoutBuilder, which an
        // AlertDialog's intrinsic-width pass cannot measure.
        dimension: size,
        child: QrImageView(data: data, size: size, backgroundColor: Colors.white), // dark-ok: QR needs white
      );
}
