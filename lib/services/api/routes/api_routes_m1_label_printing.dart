part of '../api_handler.dart';

extension ApiHandlerM1LabelPrinting on ApiHandler {
  Future<Response> _m1PrintLabel(Request request) => WhHttp(_db).run(
    request,
    [
      WarehousePermissionCodes.warehouseMobileAccess,
      PermissionCodes.inventoryView,
    ],
    (ctx) async {
      final body = await WhHttp.body(request);
      final copies = body['copies'] ?? 1;
      if (copies is! int || copies < 1 || copies > 100) {
        return _printFailure(
          422,
          'validation_failed',
          'عدد النسخ يجب أن يكون بين 1 و100.',
        );
      }
      final label = await _m1Label(body, ctx, copies);
      final terminal = await _m1DeviceTerminal(request, ctx.branchId);
      final fallback = await _m1DefaultPrinter(terminal);
      final requestedId = int.tryParse('${body['printerId'] ?? ''}');
      final visible = await _m1VisiblePrinters(ctx.branchId, null);
      final printerId = requestedId ?? fallback.printer?.id;
      final printer = visible.any((p) => p['id'] == printerId)
          ? await _db.getPrinterById(printerId)
          : null;
      if (printer == null) {
        return _printFailure(
          requestedId == null ? 409 : 404,
          requestedId == null ? 'no_printer' : 'printer_not_found',
          'لا توجد طابعة متاحة. اختر طابعة من إعدادات الحاسوب.',
        );
      }
      final requestId = '${body['requestId'] ?? ''}'.trim();
      final identity = '${body['kind']}|${body['ref']}';
      final key =
          'label|${ctx.deviceId}|$identity|${requestId.isEmpty ? '${printer.id}|$copies' : requestId}';
      final window = requestId.isEmpty
          ? _printDoubleTapWindow
          : _printReplayTtl;
      final now = DateTime.now();
      _printReplays.removeWhere(
        (_, r) => now.difference(r.at) > _printReplayTtl,
      );
      final replay = _printReplays[key];
      if (replay != null && now.difference(replay.at) <= window) {
        return _json({...replay.body, 'duplicate': true});
      }
      final job = _printInFlight[key] ??= _m1RunLabelPrint(
        key,
        label,
        printer,
        requestedId == null ? fallback.source : 'selected',
      );
      try {
        final (status, response) = await job;
        return _json(response, statusCode: status);
      } finally {
        _printInFlight.remove(key);
      }
    },
  );

  Future<BarcodeLabelItem> _m1Label(
    Map<String, Object?> body,
    WhCtx ctx,
    int copies,
  ) async {
    final ref = '${body['ref'] ?? ''}'.trim();
    if (ref.isEmpty) throw WhError('bad_request', 400);
    if (body['kind'] == 'item') {
      final id = int.tryParse(ref);
      final product =
          await _db.getProductByBarcode(ref) ??
          (id == null ? null : await _db.getProductById(id));
      if (product == null) throw WhError('item_not_found', 404);
      final barcode = product.barcode?.trim() ?? '';
      if (barcode.isEmpty) throw WhError('no_barcode', 422);
      return BarcodeLabelItem(
        name: product.name,
        barcode: barcode,
        copies: copies,
      );
    }
    if (body['kind'] == 'location') {
      final location = await locationByBarcode(_db, ref);
      if (location == null || !ctx.scope.allows(location.warehouseId)) {
        throw WhError('location_not_found', 404);
      }
      return BarcodeLabelItem(
        name: location.binCode,
        barcode: location.barcode,
        copies: copies,
      );
    }
    throw WhError('bad_request', 400);
  }

  Future<(int, Map<String, dynamic>)> _m1RunLabelPrint(
    String key,
    BarcodeLabelItem label,
    Printer printer,
    String? source,
  ) async {
    final print = RemoteLabelPrintBridge.printer;
    if (print == null) {
      return _printFailed(
        503,
        'print_unavailable',
        'افتح تطبيق الحاسوب للطباعة.',
      );
    }
    final RemotePrintOutcome outcome;
    try {
      outcome = await print(label, printer);
    } on Object catch (e) {
      debugPrint('[M1 label print] $e');
      return _printFailed(
        502,
        'print_failed',
        'تعذّرت طباعة الملصق. حاول مرة أخرى.',
      );
    }
    if (outcome.status != RemotePrintStatus.printed) {
      return _printFailed(
        502,
        outcome.status == RemotePrintStatus.printerUnreachable
            ? 'printer_unreachable'
            : 'print_failed',
        outcome.message ?? 'تأكد أن الطابعة موصولة ومشغّلة ثم حاول مرة أخرى.',
      );
    }
    final accepted = <String, dynamic>{
      'status': 'accepted',
      'duplicate': false,
      'printer': {'id': printer.id, 'name': printer.name},
      'printerSource': source,
    };
    _printReplays[key] = _PrintReplay(DateTime.now(), accepted);
    return (200, accepted);
  }
}
