// LAN-2 — خزنةٌ سمّاها حوارُ سندٍ على جهاز عميل: يقبلها المضيفُ بشروطه هو، ولا
// يستبدل بها غيرَها. المالُ يخرج منها أو لا يُكتَب شيء.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import 'api_user_context.dart';
import 'client_voucher_allocations.dart';

/// [safeId] الخزنةُ المقبولة، أو `null` حين لم يسمِّ الطلبُ خزنة؛ و[refused]
/// الردُّ حين لا تُقبل.
typedef ClientVoucherSafe = ({int? safeId, Response? refused});

/// ⚠️ الرفضُ **422 لا 409**: الصندوقُ الصادر يعدّ 409 على `vouchers` «وصل من
/// قبل» فيحذف السندَ ويضيع مالُه؛ و422 يبقيه أمام المستخدم بسببه.
Response refuseVoucher(String message, String code) => Response(422,
    body: json.encode({'success': false, 'error': message, 'code': code}),
    headers: const {'content-type': 'application/json'});

/// الخزنةُ التي يسمّيها [data] بمعرّفها العامّ، أو برقمها حين أرسلها الحوارُ بلا
/// معرّف. المصروفُ السريع لا يسمّيها هكذا فلا يمرّ من هنا.
Future<ClientVoucherSafe> resolveClientVoucherSafe(
    Request request, AppDatabase db, Map<String, dynamic> data,
    {required bool payment}) async {
  final gid = (data['safeGlobalId'] as String?)?.trim() ?? '';
  final id = data['safeId'];
  final named = gid.isNotEmpty || (data['dialog'] == true && id is int);

  Safe? safe;
  if (named) {
    safe = await (db.select(db.safes)
          ..where((s) => gid.isNotEmpty
              ? s.globalId.equals(gid)
              : s.id.equals(id as int))
          ..limit(1))
        .getSingleOrNull();
    if (safe == null || !safe.isActive || safe.deletedAt != null) {
      return (
        safeId: null,
        refused: refuseVoucher(
            tr('الخزينة المختارة غير موجودة أو موقوفة على الجهاز الرئيسي. اختر خزينة أخرى.'),
            'voucher_safe_unavailable'),
      );
    }
    final userId = ApiUserCtx.userIdOf(request);
    if (safe.branchId != null &&
        userId != null &&
        !await db.isFullBranchAccessUser(userId) &&
        !(await db.getUserAccessibleBranchIds(userId))
            .contains(safe.branchId)) {
      return (
        safeId: null,
        refused: refuseVoucher(tr('الحساب المختار يتبع فرعاً آخر'),
            'voucher_safe_other_branch'),
      );
    }
  }
  // `pos_expense` مصروفٌ من صندوق النقد. حسابُ بنكٍ أو سدادُ فاتورةِ مورّدٍ سندُ
  // صرف، وله صلاحيتُه (أو موافقةُ المدير عليها) كما في الشاشة.
  if (payment &&
      ((safe != null && safe.safeType != 'cash') ||
          ClientVoucherAllocations.isRequested(data))) {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.treasuryPaymentsCreate);
    if (denied != null) return (safeId: null, refused: denied);
  }
  return (safeId: safe?.id, refused: null);
}

/// فحصُ سند قبضٍ من غير البيع السريع (له قواعدُه): مبلغٌ موجب، فالسالبُ يُخرج نقداً،
/// وخزنةُ الحوار بشروطها. عميلٌ أقدم لا يقول إنه الحوار، فيبقى سلوكُه كما كان.
Future<Response?> refusedClientReceipt(
    Request request, AppDatabase db, Map<String, dynamic> data) async {
  final amount = data['amount'];
  final value = amount is num ? amount : num.tryParse('$amount') ?? 0;
  if (!(value > 0)) {
    return refuseVoucher('المبلغ يجب أن يكون أكبر من صفر.', 'amount_not_positive');
  }
  if (data['dialog'] != true) return null;
  return (await resolveClientVoucherSafe(request, db, data, payment: false))
      .refused;
}