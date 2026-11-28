import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../services/cheque_receipt_gateway.dart';
import 'providers.dart';

/// P4-ج — نقطةُ دخول «سند القبض بشيك» الذرّيّ للحوار (مضيف/مستقلّ ⇒ DAO مباشرةً،
/// عميل ⇒ طلبٌ واحدٌ إلى المضيف). تُستبدَل في اختبار الحوار.
final chequeReceiptGatewayProvider = Provider<ChequeReceiptSubmitter>(
  (ref) => ChequeReceiptGateway(ref.watch(databaseProvider)),
);
