import 'package:pdf/pdf.dart';

import '../../data/database/database.dart';
import '../printer_resolver.dart';
import 'barcode_label_printer.dart';
import 'barcode_label_spec.dart';
import 'label_mirror_setting.dart';
import 'label_preset_store.dart';
import 'pdf_compute_helper.dart';
import 'remote_receipt_print.dart';

typedef RemoteLabelPrinter =
    Future<RemotePrintOutcome> Function(
      BarcodeLabelItem label,
      Printer printer,
    );

abstract final class RemoteLabelPrintBridge {
  static RemoteLabelPrinter? printer;

  static Future<RemotePrintOutcome> printOnDesktop(
    BarcodeLabelItem label,
    Printer printer,
  ) async {
    final target = await PrinterResolver.resolveByPrinter(printer);
    if (target == null) {
      return const RemotePrintOutcome(RemotePrintStatus.printerUnreachable);
    }
    final spec = await LabelPresetStore.activeSpec();
    final pdf = await BarcodeLabelPrinter.buildDocument(
      [label],
      spec,
      mirror: await LabelMirrorSetting.isEnabled(),
    );
    final accepted = await PdfComputeHelper.directPrintBytes(
      printer: target,
      bytes: await PdfComputeHelper.saveToBytes(pdf),
      format: PdfPageFormat(
        spec.pageWidthMm * PdfPageFormat.mm,
        spec.pageHeightMm * PdfPageFormat.mm,
      ),
      name: label.name,
    );
    return RemotePrintOutcome(
      accepted ? RemotePrintStatus.printed : RemotePrintStatus.notPrinted,
    );
  }
}
