// ═══════════════════════════════════════════════════════════════════════════
// API VOUCHER HANDLER — سندات القبض والصرف من جهاز العميل (E-fix ١)
// ═══════════════════════════════════════════════════════════════════════════
//
// جهازُ العميل (LAN client / mirror) لا يكتب السندَ محلّيّاً: يرسل **حمولةً
// واحدة** يُعيد الخادمُ بها نفسَ ما يكتبه الجهازُ الرئيسيّ حرفاً بحرف:
//
//   • `mode = transfer` — تحويلٌ محاسبيّ (`transfer_receipt`/`transfer_payment`)
//     ⇒ [createAccountTransferVoucher]: قيدٌ بين حساب الخزينة المختار
//     والمستفيد، بلا حركةِ خزنة.
//   • `mode = standard` — سندٌ نقديّ/شيك بخزنة، ومستفيدُه قد يكون حساباً
//     تفصيليّاً لا طرفاً (`beneficiaryAccount` ⇒ `linkedAccountId`) — نفسُ
//     ما يفعله `TreasuryRepositoryImpl.createReceiptVoucher/createPaymentVoucher`.
//   • ورقةُ دفتر السندات (`bookId` + `bookNumber`) تُفحَص **داخل** معاملة
//     السند بنفس [validateVoucherBookLeaf] — خارجَ المدى أو مكرّرةً أو ملغاة
//     ⇒ `409` ولا يُكتَب شيء — ثمّ تُختَم بـ[assignVoucherBookLeaf].
//   • ختمُ المندوب والخط: يحلّه الخادمُ من خط العميل على الخادم (نفسُ
//     نهج المبيعات) — الـDAO يختم سندَ القبض بـ`stampDocumentRep`.
//
// المعرّفاتُ المحلّيّةُ للعميل لا تُوثَق: الطرفُ والخزنةُ والحساباتُ والدفترُ
// تُحَلّ بـ`globalId` أوّلاً (ثمّ الرمزُ للحساب، ثمّ المعرّف).
//
// Idempotency: الحمولةُ تحمل `globalId` السند؛ إعادةُ الإرسال (إعادةُ
// محاولةٍ أو تصريفُ صندوق الصادر) تعيد الصفَّ القائم ولا تقيّد مرّتين.

import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:shelf/shelf.dart';
import 'api_errors.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../domain/models/voucher_book.dart';
import '../cheque_receipt_jes.dart';
import '../cheque_receipt_service.dart';
import '../customer_refund_service.dart';
import '../voucher_allocation_reply.dart';
import 'api_handler_base.dart';
import 'api_user_context.dart';
import 'approval_proof.dart';
import 'client_voucher_allocations.dart';

/// A client account reference `{id, code, globalId}` → the server's account
/// id: globalId, then the chart code (seeded identically on every device),
/// then the raw id. `null` for no reference.
Future<int?> resolveClientAccountId(AppDatabase db, Object? raw) async {
  if (raw is! Map) return null;
  final gid = raw['globalId'] as String?;
  if (gid != null && gid.isNotEmpty) {
    final byGid = await (db.select(db.accounts)
          ..where((a) => a.globalId.equals(gid))
          ..limit(1))
        .getSingleOrNull();
    if (byGid != null) return byGid.id;
  }
  final code = raw['code'] as String?;
  if (code != null && code.isNotEmpty) {
    final byCode = await (db.select(db.accounts)
          ..where((a) => a.code.equals(code))
          ..limit(1))
        .getSingleOrNull();
    if (byCode != null) return byCode.id;
  }
  final id = raw['id'];
  return id is num ? id.toInt() : int.tryParse('${id ?? ''}');
}

/// The settlement currency of a client voucher → the server's id, by its code
/// and then its id. `null` when the server has no such currency: the label is
/// lost, but the money is not refused on the foreign key.
Future<int?> resolveClientCurrencyId(
    AppDatabase db, Map<String, dynamic> data) async {
  final id = data['currencyId'];
  if (id is! int) return null;
  final code = data['currencyCode'] as String? ?? '';
  final known = await (db.select(db.currencies)
        ..where((c) => c.id.equals(id) | c.code.equals(code)))
      .get();
  return (known.where((c) => c.code == code).firstOrNull ?? known.firstOrNull)
      ?.id;
}

class ApiVoucherHandler extends ApiHandlerBase {
  ApiVoucherHandler(super.db, super.wsClients);

  static const _tables = {
    'safe_transactions',
    'safes',
    'parties',
    'journal_entries',
    'accounting',
    'voucher_books',
  };

  /// POST /api/vouchers/receipt
  Future<Response> postReceiptVoucher(Request request) async {
    final perm = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.treasuryReceiptsCreate);
    if (perm != null) return perm;
    return _post(request, isReceipt: true);
  }

  /// POST /api/vouchers/payment
  Future<Response> postPaymentVoucher(Request request) async {
    final perm = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.treasuryPaymentsCreate);
    if (perm != null) return perm;
    return _post(request, isReceipt: false);
  }

  /// POST /api/vouchers/cheque-receipt — P4-ج: سندُ قبضٍ بشيك **كاملٌ في طلبٍ
  /// واحد** (السند + كلُّ الأوراق + الخصم) في معاملةٍ واحدةٍ على المضيف:
  /// `ChequeReceiptDao.createChequeReceipt`. الكتابةُ على المضيف فقط (**لا صفَّ في
  /// الصندوق الصادر**). المساراتُ القديمة (سندٌ ثمّ ورقةٌ بطلبين) تبقى لعملاء
  /// الإصدار ٢٠٠ القدامى.
  ///
  /// الصلاحيةُ: **كلتاهما** — `treasury_receipts_create` للسند و
  /// `commercial_papers_manage` للورقة (الكودان اللذان يفرضهما المساران القديمان)،
  /// كلٌّ منهما بـ**فرع المستند** (`documentBranchId` = فرعُ العمل المرسَل، وإلّا
  /// فرعُ الخزينة) لا بفرع الجهاز.
  ///
  /// الأخطاء: `422` للرفض التجاريّ (طرفٌ غائب، مبلغٌ غير صالح، حسابٌ غير مربوط)،
  /// `409` للتعارض (شيكٌ مكرَّر، فترةٌ مقفلة) — وكلاهما بعد **تراجعٍ كاملٍ**.
  Future<Response> postChequeReceipt(Request request) async {
    try {
      Map<String, dynamic>? data;
      try {
        final decoded = json.decode(await request.readAsString());
        if (decoded is Map<String, dynamic>) data = decoded;
      } on FormatException {
        data = null;
      }
      final branch = data == null ? null : await _chequeDocumentBranch(data);
      for (final code in const [
        PermissionCodes.treasuryReceiptsCreate,
        PermissionCodes.commercialPapersManage,
      ]) {
        final denied = await ApiUserCtx.requirePermission(request, db, code,
            documentBranchId: branch);
        if (denied != null) return denied;
      }
      if (data == null) {
        return errorResponse('جسم الطلب غير صالح', statusCode: 400);
      }
      final body = data;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'postChequeReceipt',
        // لا `safes` (الشيكُ لا يحرّك الخزنة) ولا `voucher_books` (لا دفترَ هنا).
        tables: {
          'safe_transactions',
          'commercial_papers',
          'parties',
          'journal_entries',
          'accounting',
          ...ClientVoucherAllocations.tablesFor(body),
        },
        body: () async {
          try {
            final cheque = await _chequeRequest(request, body);
            final (result, allocation) = await db.transaction(() async {
              final saved = await db.createChequeReceipt(cheque);
              return (saved, await _allocateCheques(body, cheque, saved));
            });
            return jsonResponse(withAllocationReply({
              'success': true,
              'serverId': result.voucherId,
              'voucherNumber': result.voucherNumber,
              'paperIds': result.paperIds,
              'duplicate': result.duplicate,
            }, allocation));
          } on ChequeReceiptException catch (e) {
            return jsonResponse(
                {'success': false, 'error': e.message, 'code': e.code},
                statusCode: 422);
          }
        },
      );
    } catch (e, st) {
      // رفضٌ تجاريٌّ من الـDAO (مكرَّر/فترة مقفلة/حساب) ⇒ 409 برسالته؛ والبنيةُ
      // التحتيّة تُحجَب (500).
      return ApiErrors.failClean(e,
          code: 'cheque_receipt_failed', st: st, statusCode: 409);
    }
  }

  /// لكلّ شيكٍ دفعةُ توزيعٍ باسم ورقته، بترتيب الشيكات (LAN-1).
  Future<VoucherAllocationReply?> _allocateCheques(Map<String, dynamic> data,
      ChequeReceiptRequest cheque, ChequeReceiptResult saved) async {
    if (!ClientVoucherAllocations.isRequested(data)) return null;
    final papers = await (db.select(db.commercialPapers)
          ..where((p) => p.id.isIn(saved.paperIds))
          ..orderBy([(p) => drift.OrderingTerm.asc(p.id)]))
        .get();
    return ClientVoucherAllocations.applyToVoucher(db, data,
        rowId: saved.voucherId,
        supplier: false,
        partyId: cheque.partyId,
        duplicate: saved.duplicate,
        cheques: [
          for (final p in papers)
            (paperGid: p.globalId ?? 'cp-id-${p.id}', amount: p.amount),
        ]);
  }

  /// فرعُ المستند: فرعُ العمل المرسَل، وإلّا فرعُ الخزينة المحدَّدة.
  Future<int?> _chequeDocumentBranch(Map<String, dynamic> data) async {
    final sent = parseIntNullable(data['branchId']);
    if (sent != null) return sent;
    final safeId = await _resolveSafe(
        parseIntNullable(data['safeId']), data['safeGlobalId'] as String?);
    if (safeId == null) return null;
    final safe = await (db.select(db.safes)..where((s) => s.id.equals(safeId)))
        .getSingleOrNull();
    return safe?.branchId;
  }

  Future<ChequeReceiptRequest> _chequeRequest(
      Request request, Map<String, dynamic> data) async {
    final userId = ApiUserCtx.userIdOf(request) ??
        await _resolveUser(parseIntNullable(data['userId']),
            data['createdByUsername'] as String?);
    final rawCheques = data['cheques'];
    final lines = <ChequeReceiptLine>[];
    if (rawCheques is List) {
      for (final c in rawCheques) {
        if (c is! Map) continue;
        final line = Map<String, dynamic>.from(c);
        final issue = DateTime.tryParse('${line['issueDate'] ?? ''}');
        final due = DateTime.tryParse('${line['dueDate'] ?? ''}');
        if (due == null) {
          throw ChequeReceiptException(
              'تاريخ استحقاق الشيك رقم ${line['paperNumber']} غير صالح.');
        }
        lines.add(ChequeReceiptLine(
          number: '${line['paperNumber'] ?? ''}'.trim(),
          amount: parseDouble(line['amount']),
          dueDate: due,
          issueDate: issue ?? DateTime.now(),
          bankName: line['bankName'] as String?,
          partyId: await _resolveParty(line),
          notes: line['notes'] as String?,
          globalId: (line['globalId'] as String?)?.trim().isEmpty ?? true
              ? null
              : (line['globalId'] as String).trim(),
        ));
      }
    }
    return ChequeReceiptRequest(
      globalId: (data['globalId'] as String?)?.trim() ?? '',
      safeId: await _resolveSafe(
          parseIntNullable(data['safeId']), data['safeGlobalId'] as String?),
      category: data['category'] as String? ?? 'customer_payment',
      partyId: await _resolveParty(data),
      lines: lines,
      description: data['description'] as String?,
      discount: parseDouble(data['discount']),
      costCenterId: parseIntNullable(data['costCenterId']),
      linkedAccountId: await _resolveAccount(data['beneficiaryAccount']),
      operatingBranchId: parseIntNullable(data['branchId']),
      userId: userId,
      currencyId: parseIntNullable(data['currencyId']),
      paymentRate: parseDoubleNullable(data['exchangeRate']),
      foreignAmount: parseDoubleNullable(data['foreignAmount']),
    );
  }

  Future<Response> _post(Request request, {required bool isReceipt}) async {
    try {
      final data =
          json.decode(await request.readAsString()) as Map<String, dynamic>;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: isReceipt ? 'postReceiptVoucher' : 'postPaymentVoucher',
        tables: {..._tables, ...ClientVoucherAllocations.tablesFor(data)},
        body: () async {
          final gid = (data['globalId'] as String?)?.trim() ?? '';
          if (gid.isEmpty) {
            return errorResponse('globalId required', statusCode: 400);
          }
          final existing = await _existingVoucher(gid);
          if (existing != null) {
            return jsonResponse(withAllocationReply({
              'success': true,
              'duplicate': true,
              'serverId': existing,
            }, await ClientVoucherAllocations.applyToVoucher(db, data,
                rowId: existing,
                supplier: !isReceipt,
                partyId: null,
                duplicate: true)));
          }
          // استرداد عميل (م12): صلاحيةٌ مستقلّة بفرع المستند (الفئةُ الجديدة وحدها —
          // عميلٌ قديمٌ لا يعرفها فيمرّ سندُه العاديُّ كما كان). والـDAO يفحصها
          // ثانيةً (والموافقةَ للمشروطة) ثمّ يفرض السببَ والسقفَ تحت قفل الطرف.
          if (!isReceipt && data['category'] == kCustomerRefundCategory) {
            final denied = await ApiUserCtx.requirePermission(
                request, db, PermissionCodes.customerRefund,
                documentBranchId: await _chequeDocumentBranch(data));
            if (denied != null) return denied;
          }
          try {
            final (id, allocation) =
                await _write(request, data, gid, isReceipt: isReceipt);
            return jsonResponse(withAllocationReply(
                {'success': true, 'serverId': id}, allocation));
          } on CustomerRefundException catch (e) {
            return jsonResponse(
                {'success': false, 'error': e.message, 'code': e.code},
                statusCode: 422);
          } on PermissionDeniedException catch (e) {
            return jsonResponse(
                {'success': false, 'error': e.message, 'code': e.code},
                statusCode: 403);
          } on VoucherBookException catch (e) {
            return jsonResponse({
              'success': false,
              'error': e.message,
              'voucherBookKey': e.key,
              'voucherBookParams': {
                for (final p in e.params.entries) p.key: p.value?.toString(),
              },
            }, statusCode: 409);
          }
        },
      );
    } catch (e) {
      return ApiErrors.fail(e, 'Failed to record voucher');
    }
  }

  /// The voucher row already written for [gid] — the plain row, or the
  /// cheque document row (`<gid>-chq`, see `_writeChequeVoucherRow`).
  Future<int?> _existingVoucher(String gid) async {
    final row = await (db.select(db.safeTransactions)
          ..where((t) => t.globalId.isIn([gid, '$gid-chq']))
          ..limit(1))
        .getSingleOrNull();
    return row?.id;
  }

  Future<(int, VoucherAllocationReply?)> _write(
    Request request,
    Map<String, dynamic> data,
    String gid, {
    required bool isReceipt,
  }) async {
    final userId = ApiUserCtx.userIdOf(request) ??
        await _resolveUser(parseIntNullable(data['userId']),
            data['createdByUsername'] as String?);
    final partyId = await _resolveParty(data);
    final safeId = await _resolveSafe(
        parseIntNullable(data['safeId']), data['safeGlobalId'] as String?);
    final treasuryAccountId = await _resolveAccount(data['treasuryAccount']);
    final beneficiaryAccountId =
        await _resolveAccount(data['beneficiaryAccount']);
    final bookId = await _resolveBook(
        parseIntNullable(data['bookId']), data['bookGlobalId'] as String?);
    final bookNumber = parseIntNullable(data['bookNumber']);
    if (data['bookId'] != null || data['bookGlobalId'] != null) {
      if (bookId == null) {
        throw VoucherBookException('دفتر السندات غير موجود.');
      }
      if (bookNumber == null) {
        throw VoucherBookException('اكتب رقم ورقة الدفتر.');
      }
    }

    final amount = parseDouble(data['amount']);
    final discount = parseDouble(data['discount']);
    final category = data['category'] as String? ?? 'other';
    final description = data['description'] as String?;
    final costCenterId = parseIntNullable(data['costCenterId']);
    final branchId = parseIntNullable(data['branchId']);
    final currencyId = await resolveClientCurrencyId(db, data);
    final paymentRate = parseDoubleNullable(data['exchangeRate']);
    final foreignAmount = parseDoubleNullable(data['foreignAmount']);
    final paperType = data['paperType'] as String?;
    final isCheque = paperType == 'cheque' || paperType == 'check';
    // SAFE-1: سندٌ بلا خزنةٍ مسمّاة يقع على صندوق صاحبه قبل الافتراضي.
    final own = isCheque ? null : await db.userCashDrawer(userId);

    return db.transaction(() async {
      // الورقةُ تُفحَص قبل أيّ كتابة — عينُ `preValidateVoucherBookLeaf`.
      if (bookId != null) {
        await db.validateVoucherBookLeaf(bookId, bookNumber!);
      }
      int txnId;
      if (data['mode'] == 'transfer') {
        if (treasuryAccountId == null) {
          throw StateError('treasury account not found on server');
        }
        txnId = await db.createAccountTransferVoucher(
          isReceipt: isReceipt,
          amount: amount,
          treasuryAccountId: treasuryAccountId,
          category: category,
          discount: discount,
          beneficiaryAccountId: beneficiaryAccountId,
          partyId: partyId,
          description: description,
          userId: userId,
          costCenterId: costCenterId,
          documentSafeId: safeId,
          globalId: gid,
          operatingBranchId: branchId,
          currencyId: currencyId,
          paymentRate: paymentRate,
          foreignAmount: foreignAmount,
        );
      } else if (isReceipt) {
        // عينُ `TreasuryRepositoryImpl.createReceiptVoucher`.
        var targetSafeId = safeId ?? own?.id ?? 1;
        if (!isCheque && safeId == null && own == null) {
          targetSafeId = (await db.getDefaultSafe())?.id ?? targetSafeId;
        }
        txnId = await db.createReceiptVoucher(
          amount: amount,
          category: category,
          discount: discount,
          description: description,
          partyId: partyId,
          safeId: isCheque ? null : targetSafeId,
          userId: userId,
          costCenterId: costCenterId,
          linkedAccountId: beneficiaryAccountId,
          globalId: gid,
          skipJournalEntry: isCheque,
          skipSafeTransaction: isCheque,
          chequeVoucherSafeId: isCheque ? targetSafeId : null,
          operatingBranchId: branchId,
          currencyId: currencyId,
          paymentRate: paymentRate,
          foreignAmount: foreignAmount,
        );
        if (isCheque && discount > 0 && partyId != null) {
          await ChequeReceiptJEs.postDiscountAllowedJournalEntry(
            db: db,
            partyId: partyId,
            discountAmount: discount,
            costCenterId: costCenterId,
          );
        }
      } else {
        // عينُ `TreasuryRepositoryImpl.createPaymentVoucher`.
        int? resolvedSafeId;
        if (!isCheque) {
          resolvedSafeId =
              safeId ?? own?.id ?? (await db.getDefaultSafe())?.id;
        }
        txnId = await db.createPaymentVoucher(
          amount: amount,
          category: category,
          discount: discount,
          description: description,
          partyId: partyId,
          safeId: resolvedSafeId,
          userId: userId,
          costCenterId: costCenterId,
          globalId: gid,
          skipJournalEntry: isCheque,
          skipSafeTransaction: isCheque,
          chequeVoucherSafeId: isCheque ? resolvedSafeId : null,
          linkedAccountId: beneficiaryAccountId,
          operatingBranchId: branchId,
          currencyId: currencyId,
          paymentRate: paymentRate,
          foreignAmount: foreignAmount,
          reason: data['reason'] as String?,
          refundApproverId: ApprovalGate.approverOf(
              request, userId, PermissionCodes.customerRefund),
        );
      }
      // عينُ `stampVoucherBookLeaf` — صفرٌ يعني «لا صفَّ سندٍ يُختَم».
      if (bookId != null && txnId > 0) {
        await db.assignVoucherBookLeaf(
            txnId: txnId, bookId: bookId, number: bookNumber!);
      }
      // سندُ الشيك هنا مستندٌ بلا مال: توزيعُه يصل مع كلّ ورقة.
      final allocation = isCheque
          ? null
          : await ClientVoucherAllocations.applyToVoucher(db, data,
              rowId: txnId, supplier: !isReceipt, partyId: partyId);
      return (txnId, allocation);
    });
  }

  Future<int?> _resolveUser(int? clientUserId, String? username) async {
    if (clientUserId != null) {
      final byId = await (db.select(db.users)
            ..where((u) => u.id.equals(clientUserId)))
          .getSingleOrNull();
      if (byId != null) return byId.id;
    }
    if (username != null && username.isNotEmpty) {
      final byName = await (db.select(db.users)
            ..where((u) => u.username.equals(username))
            ..limit(1))
          .getSingleOrNull();
      if (byName != null) return byName.id;
    }
    return null;
  }

  Future<int?> _resolveParty(Map<String, dynamic> data) async {
    final clientId = parseIntNullable(data['partyId']);
    final gid = (data['partyGlobalId'] as String?)?.trim();
    if ((clientId == null || clientId <= 0) && (gid == null || gid.isEmpty)) {
      return null;
    }
    final name = (data['partyName'] as String?)?.trim();
    return resolvePartyId(
      clientPartyId: clientId,
      partyGlobalId: gid == null || gid.isEmpty ? null : gid,
      fallbackName: name == null || name.isEmpty ? null : name,
    );
  }

  Future<int?> _resolveSafe(int? clientId, String? gid) async {
    if (gid != null && gid.isNotEmpty) {
      final byGid = await (db.select(db.safes)
            ..where((s) => s.globalId.equals(gid))
            ..limit(1))
          .getSingleOrNull();
      if (byGid != null) return byGid.id;
    }
    return clientId;
  }

  Future<int?> _resolveAccount(Object? raw) => resolveClientAccountId(db, raw);

  Future<int?> _resolveBook(int? clientId, String? gid) async {
    if (gid != null && gid.isNotEmpty) {
      final row = await db.customSelect(
        'SELECT id FROM voucher_books WHERE global_id = ? LIMIT 1',
        variables: [drift.Variable<String>(gid)],
      ).getSingleOrNull();
      if (row != null) return (row.data['id'] as num).toInt();
    }
    return clientId;
  }
}
