part of 'api_sales_handler.dart';

/// Ù…ÙØªØ§Ø­Ù Ø³ÙŠØ§Ù‚ Ø§Ù„Ø·Ù„Ø¨ Ø§Ù„Ø°ÙŠ ÙŠØ¶Ø¹ Ø¨Ù‡ Ù…Ø³Ø§Ø±ÙŒ **Ø®Ø§Ø¯Ù…ÙŠÙŒÙ‘ Ù…ÙˆØ«ÙˆÙ‚** (`/api/m1/pos/sales`)
/// Ù…ØµØ¯Ø±ÙŽ Ø§Ù„ÙØ§ØªÙˆØ±Ø©. Ø­Ù…ÙˆÙ„Ø©Ù Ø§Ù„Ø¹Ù…ÙŠÙ„ Ù„Ø§ ØªÙÙ‚Ø±Ø£ Ù„Ù‡Ø°Ø§ Ø§Ù„ØºØ±Ø¶ Ø£Ø¨Ø¯Ø§Ù‹ (Â§4: Â«Ø§Ù„Ø®Ø§Ø¯Ù… ÙˆØ­Ø¯Ù‡
/// ÙŠØ®ØªÙ… `source`Â»): Ø§Ù„Ø­Ù‚Ù„Ù Ø§Ù„Ù…Ø¬Ù‡ÙˆÙ„Ù ÙÙŠ Ø­Ù…ÙˆÙ„Ø©Ù Ù‚Ø¯ÙŠÙ…Ø© ÙŠÙØªØ¬Ø§Ù‡Ù„ Ø¨ØµÙ…Øª (Â§10).
const kTrustedSaleSourceContextKey = 'trusted_sale_source';

/// Ù‚ÙŠÙ…Ù `source` Ø§Ù„Ù…Ø¹ØªÙ…Ø¯Ø© ÙÙŠ Â§4 (Ø¨Ù„Ø§ Ù‚ÙŠÙ…Ø©Ù Ù„Ø¹Ù…ÙŠÙ„ Ø§Ù„Ø´Ø¨ÙƒØ© Ø§Ù„Ù…ÙƒØªØ¨ÙŠ: `desktop`).
const kSaleSources = {'desktop', 'm1_pos', 'cloud_rep'};

/// Ø®ØªÙ…Ù Ø§Ù„Ù…ØµØ¯Ø± + Ø±ÙØ¶Ù Ø§Ù„Ù‚ÙÙ„ + Ù…Ø³Ø§Ø±Ù ØªØµØ­ÙŠØ­ Ø§Ù„Ø¯ÙØ¹ â€” Ù…Ø³ØªØ®Ø±Ø¬Ø©ÙŒ Ù…Ù†
/// api_sales_handler.dart (Ø³Ù‚Ù Ø§Ù„Ø­Ø¬Ù…).
extension ApiSalesV201 on ApiSalesHandler {
  /// Ù…ØµØ¯Ø±Ù Ø§Ù„ÙØ§ØªÙˆØ±Ø© Ù…Ù† Ø³ÙŠØ§Ù‚ Ø§Ù„Ø·Ù„Ø¨ Ø§Ù„Ù…ÙˆØ«ÙˆÙ‚ØŒ ÙˆØ¥Ù„Ø§ `desktop`.
  String saleSourceOf(Request request) {
    final trusted = request.context[kTrustedSaleSourceContextKey];
    return trusted is String && kSaleSources.contains(trusted)
        ? trusted
        : 'desktop';
  }

  /// 409 Ø¨ÙƒÙˆØ¯ `invoice_locked` ÙˆØ±Ø³Ø§Ù„Ø©Ù Ø¹Ø±Ø¨ÙŠØ© (Ø«Ø§Ø¨ØªÙŒ ÙÙŠ Ø¬Ø³Ù… Ø§Ù„Ø§Ø³ØªØ¬Ø§Ø¨Ø©ØŒ ÙˆÙŠØµÙ†Ù‘ÙÙ‡
  /// ØµÙ†Ø¯ÙˆÙ‚Ù Ø§Ù„Ø¹Ù…ÙŠÙ„ Ø§Ù„ØµØ§Ø¯Ø± Ø±ÙØ¶Ø§Ù‹ Ù†Ù‡Ø§Ø¦ÙŠØ§Ù‹ Ù…Ù† Ù†ØµÙ‘ Ø§Ù„Ø±Ø³Ø§Ù„Ø©).
  Response invoiceLockedResponse(InvoiceLockedException e) =>
      ApiErrors.fail(e, '', statusCode: 409, code: kInvoiceLockedCode);

  /// `PUT /api/sales/<id>`: ØªØ¹Ø¯ÙŠÙ„Ù ÙØ§ØªÙˆØ±Ø©Ù Ø¨Ø§Ù„Ù€API. Ù„Ù… ÙŠÙƒÙ† Ù„Ù„Ù…Ø¶ÙŠÙ Ù…Ø³Ø§Ø±ÙŒ Ù„Ù‡ Ù‚Ø·
  /// (404)Ø› ØªØ­Øª `locked` ÙŠÙØ±ÙØ¶ ØµØ±Ø§Ø­Ø©Ù‹ Ø¨Ù€`invoice_locked` ÙƒÙŠ ÙŠÙÙ‡Ù… Ø¹Ù…ÙŠÙ„Ù 200 Ø§Ù„Ø³Ø¨Ø¨ÙŽ.
  Future<Response> putSalesInvoice(Request request, String id) async {
    try {
      await InvoiceEditPolicy.assertEditable(db.getSettingValue);
      return errorResponse('ØªØ¹Ø¯ÙŠÙ„ Ø§Ù„ÙØ§ØªÙˆØ±Ø© Ø¹Ø¨Ø± Ø§Ù„Ù€API ØºÙŠØ± Ù…Ø¯Ø¹ÙˆÙ….',
          statusCode: 404);
    } on InvoiceLockedException catch (e) {
      return invoiceLockedResponse(e);
    }
  }

  /// `PUT /api/sales/<id>/payment` â€” ØªØµØ­ÙŠØ­Ù Ø·Ø±ÙŠÙ‚Ø© Ø¯ÙØ¹ ÙØ§ØªÙˆØ±Ø©Ù ØµØ§Ø¯Ø±Ø© (Ø§Ù„Ø§Ø³ØªØ«Ù†Ø§Ø¡Ù
  /// Ø§Ù„ÙˆØ­ÙŠØ¯ Ù…Ù† Ø§Ù„Ù‚ÙÙ„). Ø§Ù„ØµÙ„Ø§Ø­ÙŠØ©Ù `sales_invoice_correct_payment` Ù„Ù„Ù…Ø³ØªØ®Ø¯Ù… Ù…Ù†
  /// Ø§Ù„Ø¬Ù„Ø³Ø© Ù„Ø§ Ù…Ù† Ø§Ù„Ø¬Ø³Ù…Ø› ÙˆØ§Ù„Ø³Ø¨Ø¨Ù Ø¥Ù„Ø²Ø§Ù…ÙŠ. Ø§Ù„Ø¬Ø³Ù…:
  /// `{paymentMethod, reason, cashAmount?, bankAmount?, clickAmount?}`.
  Future<Response> putSalesInvoicePayment(Request request, String id) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
        request,
        db,
        PermissionCodes.salesInvoiceCorrectPayment,
      );
      if (perm != null) return perm;
      final invoiceId = int.tryParse(id);
      if (invoiceId == null) {
        return errorResponse('Ù…Ø¹Ø±Ù‘Ù Ø§Ù„ÙØ§ØªÙˆØ±Ø© ØºÙŠØ± ØµØ§Ù„Ø­.', statusCode: 400);
      }
      final data =
          json.decode(await request.readAsString()) as Map<String, dynamic>;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'putSalesInvoicePayment',
        tables: const {
          'sales_invoices',
          'safe_transactions',
          'journal_entries',
          'accounting',
        },
        body: () async {
          await db.updateSalesInvoicePayment(
            invoiceId,
            '${data['paymentMethod'] ?? ''}',
            null,
            newCashAmount: parseDoubleNullable(data['cashAmount']),
            newBankAmount: parseDoubleNullable(data['bankAmount']),
            newClickAmount: parseDoubleNullable(data['clickAmount']),
            reason: data['reason'] as String?,
            userId: ApiUserCtx.userIdOf(request),
          );
          db.markTablesUpdated({db.salesInvoices, db.safeTransactions});
          return jsonResponse({'success': true, 'serverId': invoiceId});
        },
      );
    } on PermissionDeniedException catch (e) {
      return errorResponse(e.message, statusCode: 403);
    } on StateError catch (e) {
      return errorResponse(e.message, statusCode: 422);
    } catch (e, st) {
      return ApiErrors.fail(e, 'Failed to correct sales payment', st: st);
    }
  }
}
