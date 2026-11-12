import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers/sales_providers.dart';
import '../../services/printing/remote_receipt_print.dart';
import '../../services/printing/remote_label_print.dart';

/// Mount once at the root of the desktop app: lets the embedded API server
/// print a receipt on a desktop printer for a paired phone
/// (`POST /api/m1/print/receipt`) through the normal printing service.
class RemotePrintBridgeHost extends ConsumerStatefulWidget {
  const RemotePrintBridgeHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<RemotePrintBridgeHost> createState() =>
      _RemotePrintBridgeHostState();
}

class _RemotePrintBridgeHostState extends ConsumerState<RemotePrintBridgeHost> {
  RemoteReceiptPrinter? _installed;

  @override
  void initState() {
    super.initState();
    _installed = RemotePrintBridge.overService(
      ref.read(printingServiceProvider),
    );
    RemotePrintBridge.printer = _installed;
    RemoteLabelPrintBridge.printer = RemoteLabelPrintBridge.printOnDesktop;
  }

  @override
  void dispose() {
    if (identical(RemotePrintBridge.printer, _installed)) {
      RemotePrintBridge.printer = null;
      RemoteLabelPrintBridge.printer = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
