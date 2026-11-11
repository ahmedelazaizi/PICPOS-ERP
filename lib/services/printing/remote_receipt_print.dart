/// Printing a receipt on a desktop printer on behalf of a paired phone
/// (`POST /api/m1/print/receipt`).
///
/// The API server lives inside the desktop app but cannot own the Riverpod
/// container, so the app installs the real printer through
/// [RemotePrintBridge.printer] (see `RemotePrintBridgeHost`). No hook = the
/// server runs without the desktop UI (headless): the route answers
/// `print_unavailable` instead of pretending to print.
library;

import '../../data/database/database.dart';
import '../printer_resolver.dart';
import '../printing_service.dart';
import '../templated_invoice_service.dart' show TemplatePrintException;

enum RemotePrintStatus { printed, notPrinted, printerUnreachable }

class RemotePrintOutcome {
  const RemotePrintOutcome(this.status, [this.message]);
  final RemotePrintStatus status;

  /// Plain reason (Arabic, from the template pipeline) when not printed.
  final String? message;
}

typedef RemoteReceiptPrinter =
    Future<RemotePrintOutcome> Function(int invoiceId, Printer printer);

abstract final class RemotePrintBridge {
  /// Installed by the desktop app; null on a headless server and in tests
  /// that do not print.
  static RemoteReceiptPrinter? printer;

  /// The production implementation over [IPrintingService].
  static RemoteReceiptPrinter overService(IPrintingService service) =>
      (invoiceId, printer) async {
        // Never fall into the native dialog on the cashier's desktop: a
        // printer that does not resolve to a system printer is unreachable.
        if (await PrinterResolver.resolveByPrinter(printer) == null) {
          return const RemotePrintOutcome(RemotePrintStatus.printerUnreachable);
        }
        try {
          final ok = await service.printReceiptOnPrinter(
            invoiceId,
            printerId: printer.id,
          );
          return RemotePrintOutcome(
            ok ? RemotePrintStatus.printed : RemotePrintStatus.notPrinted,
          );
        } on TemplatePrintException catch (e) {
          return RemotePrintOutcome(RemotePrintStatus.notPrinted, e.message);
        }
      };
}
