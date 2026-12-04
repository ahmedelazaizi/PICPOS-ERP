// بدائل الواجهات اللازمة لبناء `AccountingService` فوق قاعدة SQLite حقيقية
// (جرد التقريب). المستودعات المحاسبية والأطراف والأصناف والمخزون حقيقية فيمرّ
// القيد بالكاتب الفعلي؛ والخزينة والإعدادات والتدقيق بدائل تُرجع الفراغ.
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/inventory_repository_impl.dart';
import 'package:picpos_erp/data/repositories/parties_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

AccountingService buildRoundingAccountingService(AppDatabase db) =>
    AccountingService(
      DriftAccountingRepository(db),
      PartiesRepositoryImpl(db),
      _Treasury(),
      DriftProductRepository(db),
      InventoryRepositoryImpl(db),
      _Settings(),
      _Audit(),
    );

class _Treasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}

class _Settings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}

class _Audit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}
