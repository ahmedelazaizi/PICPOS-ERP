import 'package:drift/drift.dart' show Variable;

import '../../core/utils/client_invoice_number.dart';
import '../database/database.dart';

/// رقم بيع جهاز العميل بصيغة التخزين على الخادم (NUM-R6). يقرأ رمز الفرع من
/// قاعدة الجهاز (نفس `branches.code` الذي يقرأه الخادم). فشل القراءة ⇒ يُعاد
/// الرقم كما هو (لا يُفشل البيع).
Future<String> stampSaleNumberForServer(
  AppDatabase db,
  String number,
  int? branchId, {
  String ipSuffix = 'CL',
  int? terminalId,
}) async {
  String? code;
  if (branchId != null) {
    try {
      final rows = await db.customSelect(
        'SELECT code FROM branches WHERE id = ?',
        variables: [Variable.withInt(branchId)],
      ).get();
      code = rows.isEmpty ? null : rows.first.data['code'] as String?;
    } catch (_) {
      return number;
    }
  }
  return stampClientInvoiceNumber(
    number,
    branchCode: code,
    ipSuffix: ipSuffix,
    terminalId: terminalId,
  );
}
