// ApiHandler - restaurant tables and kitchen routes on the main.
//
// Verbs, paths and permission codes all come from [TableOp], and one gate serves
// every operation: session -> permission -> host state -> branch -> executor.
//
// `GET /api/tables/live?alsoOrderGids=a,b` also returns the named orders when
// they are no longer live, so a branch can prune its replica.
//
// MERGE POINT: the payment and kitchen executors are `_wiredTablePayments` and
// `_wiredTableKitchen` in `ApiHandler`. While one is null its routes answer
// `503 not_enabled`.
part of '../api_handler.dart';

/// Test substitute for the payment executor behind `/api/tables/**`.
@visibleForTesting
TablePaymentApi? debugTablePaymentApi;

/// Test substitute for the kitchen executor behind `/api/kitchen/**` and cart.
@visibleForTesting
TableKitchenApi? debugTableKitchenApi;

const _paymentOps = {
  TableOp.reservePayment,
  TableOp.paymentStatus,
  TableOp.releasePayment,
  TableOp.confirmPayment,
  TableOp.resolvePayment,
};
const _kitchenOps = {TableOp.cart, TableOp.workOrderStatus, TableOp.reprint};

/// restaurant tables and kitchen routes (see [ApiHandler]).
extension ApiHandlerTableRoutes on ApiHandler {
  void _registerTableRoutes(Router router) {
    for (final op in TableOp.values) {
      router.add(op.method, op.routePattern(),
          (Request request) => _tableRequest(op, request));
    }
  }

  TablePaymentApi? get _tablePayments =>
      debugTablePaymentApi ?? _wiredTablePayments;

  TableKitchenApi? get _tableKitchen =>
      debugTableKitchenApi ?? _wiredTableKitchen;

  /// The one `onCommitted` hook every table executor gets.
  void _publishTableChanges(List<String> tables) {
    unawaited(ApiHandlerBase.withBroadcast(
      endpointLabel: 'tables',
      tables: tables.toSet(),
      body: () async {},
    ));
  }

  /// [phoneBranchId] marks a request of the phone routes, which have already
  /// checked the paired device's kind and branch.
  Future<Response> _tableRequest(TableOp op, Request request,
      {int? phoneBranchId}) async {
    try {
      final denied = await ApiUserCtx.requirePermission(
              request, _db, op.permission) ??
          (op.method == 'GET'
              ? null
              : await ClientFeatureSchemaGate.denial(request, _db));
      if (denied != null) return denied;
      // The fallback database is not the restaurant's: never serve from it.
      if (PostgresConfig.isOfflineFallback) {
        throw TableApiException(TableErrorCode.hostDegraded);
      }
      if ((_paymentOps.contains(op) && _tablePayments == null) ||
          (_kitchenOps.contains(op) && _tableKitchen == null)) {
        return _tableNotEnabled();
      }
      final actor = await _tableActor(
          request, ApiUserCtx.userIdOf(request)!, phoneBranchId);
      final params = {
        for (final e in request.params.entries)
          e.key: Uri.decodeComponent(e.value),
      };
      final gate = TableBranchGate(_db);
      if (op == TableOp.live) {
        final also = [
          for (final v in request.url.queryParametersAll['alsoOrderGids'] ??
              const <String>[])
            ...v.split(','),
        ];
        final snapshot =
            await _tableCommands.live(actor, alsoOrderGids: also);
        return _json((await gate.visible(actor.userId, snapshot)).toJson());
      }
      if (op == TableOp.paymentStatus) {
        await gate.requirePayments(actor.userId, [params['paymentGid']!]);
        final state =
            await _tablePayments!.status(actor, params['paymentGid']!);
        return _json(state.toJson());
      }
      final command = await _tableCommand(op, request, params);
      await gate.requireCommand(actor.userId, command);
      if (phoneBranchId != null && command is SubmitTableCartCommand) {
        await _m1RequireBranchProducts(command, phoneBranchId);
      }
      if (command is ReservePaymentCommand &&
          (command.parts.length > 1 ||
              command.parts.any((p) => p.splitLabel != null))) {
        final splitDenied = await ApiUserCtx.requirePermission(
            request, _db, PermissionCodes.tablesSplitBill);
        if (splitDenied != null) return splitDenied;
      }
      return _json(await _runTableCommand(actor, command));
    } on TableApiException catch (e) {
      return _json(e.toBody(), statusCode: e.code.status);
    } catch (e, stack) {
      await DiagnosticLogger.log(
          'TABLE-ROUTE', '${op.name} failed: $e\n$stack');
      final error = TableApiException(TableErrorCode.internal);
      return _json(error.toBody(), statusCode: error.code.status);
    }
  }

  Future<Map<String, dynamic>> _runTableCommand(
      TableActor actor, TableCommand command) async {
    return switch (command) {
      OpenTableCommand c => (await _tableCommands.open(actor, c)).toJson(),
      SetTableStatusCommand c =>
        (await _tableCommands.setStatus(actor, c)).toJson(),
      DiscardEmptyOrderCommand c =>
        (await _tableCommands.discardEmptyOrder(actor, c)).toJson(),
      SetOrderDiscountCommand c =>
        (await _tableCommands.setDiscount(actor, c)).toJson(),
      SetOrderTaxCommand c =>
        (await _tableCommands.setTax(actor, c)).toJson(),
      SetItemNotesCommand c =>
        (await _tableCommands.setItemNotes(actor, c)).toJson(),
      RequestBillCommand c =>
        (await _tableCommands.requestBill(actor, c)).toJson(),
      TransferOrderCommand c =>
        (await _tableCommands.transfer(actor, c)).toJson(),
      MergeOrdersCommand c =>
        (await _tableCommands.merge(actor, c)).toJson(),
      CancelOrderCommand c =>
        (await _tableCommands.cancel(actor, c)).toJson(),
      CloseOrderCommand c => (await _tableCommands.close(actor, c)).toJson(),
      SetGuestCountCommand c =>
        (await _tableCommands.setGuestCount(actor, c)).toJson(),
      SetOrderCustomerCommand c =>
        (await _tableCommands.setCustomer(actor, c)).toJson(),
      BookTableCommand c => (await _tableCommands.book(actor, c)).toJson(),
      CancelBookingCommand c =>
        (await _tableCommands.cancelBooking(actor, c)).toJson(),
      SeatBookingCommand c =>
        (await _tableCommands.seatBooking(actor, c)).toJson(),
      NoShowBookingCommand c =>
        (await _tableCommands.noShowBooking(actor, c)).toJson(),
      ReservePaymentCommand c =>
        (await _tablePayments!.reserve(actor, c)).toJson(),
      ReleasePaymentCommand c =>
        (await _tablePayments!.release(actor, c)).toJson(),
      ConfirmPaymentCommand c =>
        (await _tablePayments!.confirm(actor, c)).toJson(),
      ResolvePaymentCommand c =>
        (await _tablePayments!.resolve(actor, c)).toJson(),
      SubmitTableCartCommand c =>
        (await _tableKitchen!.submitCart(actor, c)).toJson(),
      SetWorkOrderStatusCommand c =>
        (await _tableKitchen!.setStatus(actor, c)).toJson(),
      ReprintWorkOrderCommand c =>
        (await _tableKitchen!.reprint(actor, c)).toJson(),
    };
  }

  Future<TableCommand> _tableCommand(
      TableOp op, Request request, Map<String, String> params) async {
    final text = await request.readAsString();
    try {
      final body = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      return TableCommand.parse(
        op,
        params: params,
        body: body as Map<String, dynamic>,
        idempotencyKey: request.headers[kTableIdempotencyHeader],
        approvalProof: request.headers['x-approval-proof'],
      );
    } on FormatException {
      throw TableApiException(TableErrorCode.validationFailed);
    } on TypeError {
      // A field of the wrong JSON type.
      throw TableApiException(TableErrorCode.validationFailed);
    }
  }

  /// Identity is the signed session's and the paired device's, never the body's.
  Future<TableActor> _tableActor(
      Request request, int userId, int? phoneBranchId) async {
    final user = await (_db.select(_db.users)
          ..where((u) => u.id.equals(userId)))
        .getSingle();
    final branchId = phoneBranchId ??
        (await ApiRequestBranch.resolve(request, _db, userId)).branchId;
    Future<bool> granted(String code) async =>
        await _db.userGrantMode(userId, code, branchId: branchId) ==
        PermissionCodes.grantAllow;
    return TableActor(
      userId: userId,
      userName: user.displayName,
      origin: phoneBranchId == null ? TableOrigin.branch : TableOrigin.phone,
      deviceId: request.context['lanDeviceId'] as String?,
      branchId: branchId,
      canDiscount: await granted(PermissionCodes.tablesDiscount),
      canCancelSent: await granted(PermissionCodes.tablesCancel),
    );
  }

  Response _tableNotEnabled() => _json({
        'error': 'not_enabled',
        'code': 'not_enabled',
        'message': tr('هذه العملية غير مفعّلة على الجهاز الرئيسي بعد.'),
      }, statusCode: 503);
}
