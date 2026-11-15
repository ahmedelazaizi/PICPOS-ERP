import '../../core/utils/client_invoice_number.dart';
import 'database.dart';
import 'sync_interceptor.dart';

extension ClientVoucherNumbering on AppDatabase {
  Future<String> stampClientVoucherNumber(
    String number,
    int? branchId,
  ) async {
    if (!SyncInterceptor.isClientMode) return number;
    final terminalId = int.tryParse(await getSettingValue('pos_terminal_id') ?? '');
    String? branchCode;
    if (branchId != null) {
      branchCode = (await (select(branches)
            ..where((branch) => branch.id.equals(branchId))
            ..limit(1))
          .getSingleOrNull())
          ?.code;
    }
    return stampClientInvoiceNumber(
      number,
      branchCode: branchCode,
      ipSuffix: 'CL',
      terminalId: terminalId,
    );
  }
}
