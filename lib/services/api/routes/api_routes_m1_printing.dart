// Cashier phone → DESKTOP printers: `GET /api/m1/printers` lists the printers
// the phone may choose (and which one is its terminal's), `POST
// /api/m1/print/receipt` prints a sale receipt through the desktop's normal
// printing pipeline (templates, bindings, activity log). Scope = the `pos`
// scope of the other M1 routes (`_m1PosScope`).
part of '../api_handler.dart';

/// A finished print kept for [_printReplayTtl] so a repeated request (network
/// retry, double tap) answers the same without printing a second sheet.
class _PrintReplay {
  _PrintReplay(this.at, this.body);
  final DateTime at;
  final Map<String, dynamic> body;
}

const Duration _printReplayTtl = Duration(minutes: 10);

/// Without a client `requestId` only a very recent repeat is a duplicate.
const Duration _printDoubleTapWindow = Duration(seconds: 15);
final Map<String, _PrintReplay> _printReplays = {};
final Map<String, Future<(int, Map<String, dynamic>)>> _printInFlight = {};

@visibleForTesting
void debugResetM1PrintReplays() {
  _printReplays.clear();
  _printInFlight.clear();
}

extension ApiHandlerM1PrintingRoutes on ApiHandler {
  void _registerM1PrintingRoutes(Router router) {
    router.get('/api/m1/printers', _m1PrintersList);
    router.post('/api/m1/print/receipt', _m1PrintReceipt);
    router.post('/api/m1/print/label', _m1PrintLabel);
  }

  Response _printFailure(int status, String code, String message) => _json({
    'status': 'failed',
    'error': code,
    'message': message,
  }, statusCode: status);

  /// The terminal this device is bound to, only if it belongs to [branchId].
  Future<({int id, String name, int branchId})?> _m1DeviceTerminal(
    Request request,
    int branchId,
  ) async {
    final deviceId = request.context['lanDeviceId'] as String?;
    if (deviceId == null || deviceId.isEmpty) return null;
    final terminal = await _db.lanDeviceTerminal(deviceId);
    return terminal != null && terminal.branchId == branchId ? terminal : null;
  }

  /// The printer a receipt from this device prints on by default: the one
  /// assigned to its terminal, else the branch's default receipt printer.
  Future<({Printer? printer, String? source})> _m1DefaultPrinter(
    ({int id, String name, int branchId})? terminal,
  ) async {
    if (terminal != null) {
      final assigned = await _db.getPrinterById(
        await _db.terminalReceiptPrinterId(terminal.id),
      );
      if (assigned != null && assigned.isActive && assigned.deletedAt == null) {
        return (printer: assigned, source: 'terminal');
      }
    }
    final branchDefault = await _db.getActivePrinterByPurpose('pos_receipt');
    return branchDefault == null
        ? (printer: null, source: null)
        : (printer: branchDefault, source: 'branch');
  }

  /// Active printers this device may see: unassigned ones, and those assigned
  /// to a terminal of the device's own branch (other branches' are hidden).
  Future<List<Map<String, dynamic>>> _m1VisiblePrinters(
    int branchId,
    int? defaultPrinterId,
  ) async {
    final terminals = await (_db.select(_db.posTerminals)).get();
    final assignedTo = <int, ({int id, String name, int branchId})>{};
    for (final t in terminals) {
      final printerId = await _db.terminalReceiptPrinterId(t.id);
      if (printerId != null && t.isActive) {
        assignedTo[printerId] = (id: t.id, name: t.name, branchId: t.branchId);
      }
    }
    final out = <Map<String, dynamic>>[];
    for (final p in await _db.getActivePrinters()) {
      if (p.deletedAt != null) continue;
      final owner = assignedTo[p.id];
      if (owner != null && owner.branchId != branchId) continue;
      out.add({
        'id': p.id,
        'name': p.name,
        'role': _m1PrinterRole(p),
        'purpose': p.purpose,
        'connectionType': _m1ConnectionType(p.printerType),
        'paperWidthMm': p.paperWidthMm,
        'terminalId': owner?.id,
        'terminalName': owner?.name,
        'isTerminalDefault': p.id == defaultPrinterId,
      });
    }
    return out;
  }

  String _m1PrinterRole(Printer p) {
    if ((p.paperWidthMm ?? 0) >= 190) return 'a4';
    return switch (p.purpose) {
      'pos_receipt' => 'receipt',
      'kitchen' => 'kitchen',
      'barcode' || 'label' => 'label',
      final other => other,
    };
  }

  String _m1ConnectionType(String printerType) => switch (printerType) {
    'thermal' => 'com',
    'usb' || 'network' => printerType,
    final other => other,
  };

  Future<Response> _m1PrintersList(Request request) async {
    if (request.context['lanDeviceKind'] == 'warehouse') {
      return WhHttp(_db).run(request, [
        WarehousePermissionCodes.warehouseMobileAccess,
        PermissionCodes.inventoryView,
      ], (ctx) => _m1PrintersForBranch(request, ctx.branchId));
    }
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posAccess,
    );
    if (denied != null) return denied;
    final scope = await _m1PosScope(request, write: false);
    if (scope == null) {
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    }
    final (_, branchId, _) = scope;
    return _m1PrintersForBranch(request, branchId);
  }

  Future<Response> _m1PrintersForBranch(Request request, int branchId) async {
    final terminal = await _m1DeviceTerminal(request, branchId);
    final fallback = await _m1DefaultPrinter(terminal);
    return _json({
      'terminal': terminal == null
          ? null
          : {'id': terminal.id, 'name': terminal.name},
      'defaultPrinterId': fallback.printer?.id,
      'defaultSource': fallback.source,
      'printers': await _m1VisiblePrinters(branchId, fallback.printer?.id),
    });
  }

  Future<Response> _m1PrintReceipt(Request request) async {
    final denied = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posAccess,
    );
    if (denied != null) return denied;
    final scope = await _m1PosScope(request, write: false);
    if (scope == null) {
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    }
    final (userId, branchId, _) = scope;
    final Map<String, dynamic> body;
    try {
      body = (jsonDecode(await request.readAsString()) as Map)
          .cast<String, dynamic>();
    } catch (_) {
      return _printFailure(
        400,
        'validation_failed',
        'بيانات الطباعة غير صالحة.',
      );
    }
    if ('${body['documentType'] ?? 'sales_receipt'}' != 'sales_receipt') {
      return _printFailure(
        422,
        'unsupported_document',
        'نوع المستند غير مدعوم للطباعة من الهاتف.',
      );
    }
    final invoice = await _m1PrintInvoice(body, userId, branchId);
    if (invoice == null) {
      return _printFailure(404, 'invoice_not_found', 'الفاتورة غير موجودة.');
    }
    final terminal = await _m1DeviceTerminal(request, branchId);
    final requestedId = int.tryParse('${body['printerId'] ?? ''}');
    final fallback = await _m1DefaultPrinter(terminal);
    Printer? printer = fallback.printer;
    var source = fallback.source;
    if (requestedId != null) {
      final visible = await _m1VisiblePrinters(branchId, null);
      printer = visible.any((p) => p['id'] == requestedId)
          ? await _db.getPrinterById(requestedId)
          : null;
      source = 'selected';
      if (printer == null) {
        return _printFailure(
          404,
          'printer_not_found',
          'الطابعة المحددة غير متاحة على الحاسوب.',
        );
      }
    }
    if (printer == null) {
      return _printFailure(
        409,
        'no_printer',
        'لا توجد طابعة إيصالات مضبوطة على الحاسوب لهذه النقطة.',
      );
    }
    final deviceId = '${request.context['lanDeviceId'] ?? ''}';
    final requestId = '${body['requestId'] ?? ''}'.trim();
    final key = requestId.isEmpty
        ? '$deviceId|${invoice.id}|${printer.id}'
        : '$deviceId|${invoice.id}|$requestId';
    final window = requestId.isEmpty ? _printDoubleTapWindow : _printReplayTtl;
    final now = DateTime.now();
    _printReplays.removeWhere((_, r) => now.difference(r.at) > _printReplayTtl);
    final replay = _printReplays[key];
    if (replay != null && now.difference(replay.at) <= window) {
      return _json({...replay.body, 'duplicate': true});
    }
    final job = _printInFlight[key] ??= _m1RunPrint(
      key,
      invoice,
      printer,
      source,
    );
    try {
      final (status, result) = await job;
      return _json(result, statusCode: status);
    } finally {
      _printInFlight.remove(key);
    }
  }

  Future<SalesInvoiceData?> _m1PrintInvoice(
    Map<String, dynamic> body,
    int userId,
    int branchId,
  ) async {
    final globalId = '${body['globalId'] ?? ''}'.trim();
    final number = '${body['invoiceNumber'] ?? ''}'.trim();
    final id = int.tryParse('${body['invoiceId'] ?? body['id'] ?? ''}');
    if (globalId.isEmpty && number.isEmpty && id == null) return null;
    return (_db.select(_db.salesInvoices)..where(
          (i) =>
              i.userId.equals(userId) &
              i.branchId.equals(branchId) &
              (globalId.isNotEmpty
                  ? i.globalId.equals(globalId)
                  : number.isNotEmpty
                  ? i.invoiceNumber.equals(number)
                  : i.id.equals(id!)),
        ))
        .getSingleOrNull();
  }

  (int, Map<String, dynamic>) _printFailed(
    int status,
    String code,
    String message,
  ) => (status, {'status': 'failed', 'error': code, 'message': message});

  Future<(int, Map<String, dynamic>)> _m1RunPrint(
    String key,
    SalesInvoiceData invoice,
    Printer printer,
    String? source,
  ) async {
    final printFn = RemotePrintBridge.printer;
    if (printFn == null) {
      return _printFailed(
        503,
        'print_unavailable',
        'الطباعة من الحاسوب غير متاحة: التطبيق المكتبي غير مفتوح على هذا الخادم.',
      );
    }
    final RemotePrintOutcome outcome;
    try {
      outcome = await printFn(invoice.id, printer);
    } catch (e) {
      debugPrint('[M1 print] failed: ');
      return _printFailed(
        500,
        'print_failed',
        'تعذّرت الطباعة على الحاسوب. حاول مرة أخرى.',
      );
    }
    switch (outcome.status) {
      case RemotePrintStatus.printerUnreachable:
        return _printFailed(
          502,
          'printer_unreachable',
          'تعذّر الوصول إلى الطابعة «${printer.name}» من الحاسوب. '
              'تأكد أنها موصولة ومشغّلة.',
        );
      case RemotePrintStatus.notPrinted:
        return _printFailed(
          502,
          'print_failed',
          outcome.message ?? 'لم تخرج الورقة من الطابعة «${printer.name}».',
        );
      case RemotePrintStatus.printed:
        final accepted = <String, dynamic>{
          'status': 'accepted',
          'duplicate': false,
          'invoiceNumber': invoice.invoiceNumber,
          'printer': {'id': printer.id, 'name': printer.name},
          'printerSource': source,
        };
        _printReplays[key] = _PrintReplay(DateTime.now(), accepted);
        return (200, accepted);
    }
  }
}
