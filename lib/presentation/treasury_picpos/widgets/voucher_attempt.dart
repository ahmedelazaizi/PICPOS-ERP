import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/utils/uuid_v7.dart';
import '../../../domain/models/voucher_book.dart' show VoucherBookException;
import '../../../services/cheque_receipt_service.dart'
    show ChequeReceiptException;
import '../../../services/customer_refund_service.dart'
    show CustomerRefundException;
import '../../../services/server_rejected_exception.dart';
import '../../../services/write_router.dart';
import '../screens/voucher_form_picpos.dart' show VoucherSubmission;

/// محاولةُ حفظ سندٍ من شاشةٍ بعينها (LAN-2).
///
/// المرآةُ بلا صندوقٍ صادر: ردٌّ ضاع يعود خطأً والشاشةُ باقيةٌ ببياناتها، وقد كُتب
/// السندُ على المضيف. «حفظ» ثانيةً بالبيانات نفسها يحمل المعرّفَ نفسه، فيعيد
/// المضيفُ السندَ القائم ولا يكتب ثانياً.
class VoucherAttempt {
  var _gid = UuidV7.generate();
  final _papers = <int, String>{};

  /// ما أُرسل آخرَ مرّة، وما أُرسل ولم يُعرف أكُتب أم لا.
  String? _sent, _unknown;

  bool get uncertain => _unknown != null;

  /// هل هذه إعادةٌ لسندٍ لم يُعرف مصيرُه؟
  bool get repeated => _unknown != null && _sent == _unknown;

  /// معرّفُ السند الذي بياناتُه [data]، أو `null` حين تراجع المستخدم. يُنادى قبل
  /// أوّل إرسال. [client]: الكاتبُ محلّياً لا يعيد معرّفاً، فلكلّ حفظٍ معرّفُه.
  Future<String?> begin(BuildContext context, List<Object?> data,
      {required bool client}) async {
    if (!client) {
      done();
      return _gid;
    }
    final now = data.join('\u0001');
    if (_unknown != null && _unknown != now) {
      if (!await _confirmSecond(context)) return null;
      done();
    }
    _sent = now;
    return _gid;
  }

  /// معرّفُ الشيك رقم [index] في هذه المحاولة.
  String paper(int index) => _papers.putIfAbsent(index, UuidV7.generate);

  /// رفضُ المضيف جواب؛ وغيرُه بعد الإرسال لا يُعرف معه أكُتب السندُ أم لا.
  void failed(Object error) {
    final known = switch (error) {
      MirrorOfflineException e => e.isRefusal,
      CustomerRefundException e => e.code != 'refund_needs_server',
      ChequeReceiptException e => e.code != 'cheque_receipt_offline',
      VoucherBookException _ => true,
      _ => serverRejectionOf(error) != null,
    };
    if (!known) _unknown ??= _sent;
  }

  /// حُفظ السند: ما بعده سندٌ جديد.
  void done() {
    _gid = UuidV7.generate();
    _papers.clear();
    _sent = _unknown = null;
  }
}

/// بياناتُ سند الشاشة الكاملة التي تميّزه عن غيره. التوزيعُ ليس منها: السحبُ قد
/// يعيد حسابَه، والمضيفُ يعيد ما وزّعه أوّلَ مرّة. ورقمُ شيكٍ من دفترٍ معاينةٌ تتقدّم
/// وحدَها.
List<Object?> voucherSignature(VoucherSubmission v) => [
      v.partyId, v.date, v.method, v.safeId, v.costCenterId, v.grossAmount,
      v.discount, v.commissionPercent, v.notes, v.chequeBookId,
      v.beneficiaryAccountId, v.treasuryAccountId, v.bookId, v.bookNumber,
      for (final c in v.cheques) ...[
        if (v.chequeBookId == null) c.number,
        c.bank, c.dueDate, c.amount, c.drawer, c.drawerAccountId,
      ],
    ];

/// البياناتُ تغيّرت بعد إرسالٍ لم يُعرف مصيرُه: السندُ الأوّلُ ربّما قُيّد.
Future<bool> _confirmSecond(BuildContext context) async {
  final proceed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('السند السابق ربما سُجِّل')),
      content: Text(tr(
          'انقطع الاتصال قبل أن يؤكّد الجهاز الرئيسي السند السابق، ثم تغيّرت البيانات. راجع كشف الحساب أولاً: الحفظ الآن يسجّل سنداً آخر.')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('إلغاء'))),
        ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('احفظ سنداً آخر'))),
      ],
    ),
  );
  return proceed == true;
}
