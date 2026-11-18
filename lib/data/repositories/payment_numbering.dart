import '../database/database.dart';
import '../database/document_sequence_allocator.dart';

/// رقم توزيع الدفع مستقل عن رقم سند الخزينة؛ الطوابع القديمة لا تُعاد كتابتها.
Future<String> allocatePaymentNumber(
  AppDatabase db, {
  int? branchId,
  int? terminalId,
}) => db.transaction(() async {
  final branch = branchId == null ? null : await db.getBranchById(branchId);
  final station = terminalId == null ? '' : 'T$terminalId-';
  final branchCode = branch?.code;
  final prefix =
      '${branchCode == null || branchCode.isEmpty ? '' : '$branchCode-'}${station}PAY-';
  return allocateDocumentNumber(
    db,
    prefix: prefix,
    table: 'payments',
    column: 'payment_number',
  );
});
