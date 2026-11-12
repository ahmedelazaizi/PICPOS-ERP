import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';

import 'label_builder.dart';
import 'desktop_label_destination.dart';

/// Why a label did not reach paper, in the app's own terms.
/// `permissionDenied`: Android refused (or the user declined) the Bluetooth
/// permission; `printerNotFound`: the chosen printer could not be reached
/// (off, out of range or no longer paired). Both keep the label queued.
enum LabelPrintStatus {
  printed,
  noPrinter,
  permissionDenied,
  printerNotFound,
  queued,
}

class LabelPrintResult {
  const LabelPrintResult(this.status, [this.error]);
  final LabelPrintStatus status;

  /// `PrinterException.code` when [status] is queued (bluetoothOff, ...).
  final String? error;
}

/// Printing port of the app. The label is rendered by [buildLabelReceipt]
/// (transport independent); a port only decides where the bytes go.
/// A failed print NEVER touches stock or documents.
abstract class LabelPrinter {
  /// True once a printer (Bluetooth or network) is chosen in Settings.
  bool get hasPrinter;
  String? get printerName;
  Future<LabelPrintResult> printLabel(
    WhLabelData label, {
    int copies = 1,
    String locale = 'ar',
  });
}

/// Honest default: nothing is connected, and it says so.
class NoPrinter implements LabelPrinter {
  const NoPrinter();
  @override
  bool get hasPrinter => false;
  @override
  String? get printerName => null;
  @override
  Future<LabelPrintResult> printLabel(
    WhLabelData label, {
    int copies = 1,
    String locale = 'ar',
  }) async => const LabelPrintResult(LabelPrintStatus.noPrinter);
}

/// ESC/POS over `PrintService` (Bluetooth SPP or network raw TCP, 58/80 mm).
class ServiceLabelPrinter implements LabelPrinter {
  ServiceLabelPrinter(
    this.service, {
    ReceiptRasterizer? rasterizer,
    this.desktop,
  }) : _raster = rasterizer ?? rasterizeReceipt;
  final PrintService service;
  final DesktopLabelDestination? desktop;
  final ReceiptRasterizer _raster;

  @override
  bool get hasPrinter =>
      desktop?.selected == true || service.settings.hasPrinter;
  @override
  String? get printerName => desktop?.selected == true
      ? desktop!.printerName ?? desktop!.printers?.defaultPrinter?.name
      : service.settings.name ?? service.settings.address;

  @override
  Future<LabelPrintResult> printLabel(
    WhLabelData label, {
    int copies = 1,
    String locale = 'ar',
  }) async {
    if (!hasPrinter) return const LabelPrintResult(LabelPrintStatus.noPrinter);
    if (desktop?.selected == true) {
      try {
        await desktop!.print(label, copies);
        return const LabelPrintResult(LabelPrintStatus.printed);
      } on ApiError catch (e) {
        return LabelPrintResult(LabelPrintStatus.printerNotFound,
          e.kind == ApiErrorKind.forbidden ? 'permission_denied' : e.code);
      }
    }
    final receipt = buildLabelReceipt(label, copies: copies, locale: locale);
    final out = await service.print(
      'label-${label.kind}-${label.barcode}',
      label.title,
      (paper) => _raster(receipt, paper),
    );
    if (out.status == PrintStatus.printed) {
      return const LabelPrintResult(LabelPrintStatus.printed);
    }
    return switch (out.error) {
      'permission' || 'permissionBlocked' => LabelPrintResult(
        LabelPrintStatus.permissionDenied,
        out.error,
      ),
      'connectFailed' when service.settings.kind == PrinterKind.bluetooth =>
        LabelPrintResult(LabelPrintStatus.printerNotFound, out.error),
      _ => LabelPrintResult(LabelPrintStatus.queued, out.error),
    };
  }
}
