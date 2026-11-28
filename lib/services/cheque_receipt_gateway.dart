// P4-ج — بوّابةُ سند القبض بشيك: **نقطةُ دخولٍ واحدة** للحوار.
//
//  • جهازٌ مضيف/مستقلّ: [ChequeReceiptDao.createChequeReceipt] مباشرةً على قاعدته
//    (معاملةٌ واحدة).
//  • عميلُ شبكة: طلبٌ واحدٌ إلى المضيف عبر [ClientChequeReceiptInterceptor]
//    (`POST /api/vouchers/cheque-receipt`) — **بلا صفٍّ في الصندوق الصادر**،
//    ولا كتابةَ محلّيّة. انقطاعُ الاتصال يُرفَض برسالةٍ واضحة.
//
// الحوارُ يستدعيها **مرّةً واحدة**؛ وكلُّ فشلٍ يُرمى [ChequeReceiptException]
// برسالته الحقيقيّة (أو خطأٌ آخرُ كما هو) فلا يُعرَض «نجاح».

import '../data/database/database.dart';
import 'cheque_receipt_service.dart';
import 'client_write_interceptor.dart';

/// واجهةُ نقطة الدخول — يستبدلها اختبارُ الحوار (لا قاعدةَ حقيقيّةً في ويدجت).
abstract interface class ChequeReceiptSubmitter {
  Future<ChequeReceiptResult> submit(ChequeReceiptRequest request);
}

class ChequeReceiptGateway implements ChequeReceiptSubmitter {
  ChequeReceiptGateway(this._db);

  final AppDatabase _db;

  @override
  Future<ChequeReceiptResult> submit(ChequeReceiptRequest request) async {
    final remote = await ClientChequeReceiptInterceptor.submit(request);
    if (remote != null) return remote;
    return _db.createChequeReceipt(request);
  }
}
