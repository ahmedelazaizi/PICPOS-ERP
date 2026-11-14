import '../../core/permissions/permission_codes.dart';
import 'ambient_permission_gate.dart';
import 'package:drift/drift.dart';
import '../database/database.dart';
import '../../domain/models/loyalty_redeem_rules.dart'
    show kLoyaltyMaxRedeemPercentKey, kLoyaltyDefaultMaxRedeemPercent;
import '../../domain/repositories/loyalty_repository.dart';

class LoyaltyRepositoryImpl implements ILoyaltyRepository {
  final AppDatabase _db;

  LoyaltyRepositoryImpl(this._db);

  @override
  Stream<List<LoyaltyProgram>> watchLoyaltyPrograms() {
    return _db.select(_db.loyaltyPrograms).watch();
  }

  @override
  Future<void> createLoyaltyProgram(LoyaltyProgramsCompanion program) async {
    await _db.requireAmbientPermission(PermissionCodes.loyaltyManage, 'إدارة برنامج الولاء');
    await _db.transaction(() async {
      final data = _syncRate(program);
      if (!data.isActive.present || data.isActive.value) {
        await _db.deactivateOtherLoyaltyPrograms(null);
      }
      await _db.into(_db.loyaltyPrograms).insert(data);
    });
  }

  @override
  Future<void> updateLoyaltyProgram(int id, LoyaltyProgramsCompanion program) async {
    await _db.requireAmbientPermission(PermissionCodes.loyaltyManage, 'إدارة برنامج الولاء');
    await _db.transaction(() async {
      final data = _syncRate(program);
      if (data.isActive.present && data.isActive.value) {
        // برنامجٌ نشطٌ واحد: تفعيلُ هذا يعطّل البقية.
        await _db.deactivateOtherLoyaltyPrograms(id);
      }
      await (_db.update(_db.loyaltyPrograms)..where((p) => p.id.equals(id)))
          .write(data);
    });
  }

  /// مصدرٌ واحدٌ للمعدّل: ما تكتبه الشاشة (`pointsPerUnit`) يُنسخ إلى
  /// `pointsPerCurrency` أيضاً فلا يتباعد الحقلان.
  LoyaltyProgramsCompanion _syncRate(LoyaltyProgramsCompanion c) =>
      c.pointsPerUnit.present
          ? c.copyWith(pointsPerCurrency: Value(c.pointsPerUnit.value))
          : c;

  @override
  Future<double> getMaxRedeemPercent() async =>
      double.tryParse(await _db.getSettingValue(kLoyaltyMaxRedeemPercentKey) ?? '') ??
      kLoyaltyDefaultMaxRedeemPercent;

  @override
  Future<void> setMaxRedeemPercent(double percent) async {
    await _db.requireAmbientPermission(PermissionCodes.loyaltyManage, 'إدارة برنامج الولاء');
    if (percent <= 0 || percent > 100) {
      throw const LoyaltyException('النسبة القصوى يجب أن تكون بين 0 و100');
    }
    await _db.setSetting(kLoyaltyMaxRedeemPercentKey, percent.toString());
  }

  @override
  Future<void> deleteLoyaltyProgram(int id) async {
    await _db.requireAmbientPermission(PermissionCodes.loyaltyManage, 'إدارة برنامج الولاء');
    final customers = await _db.loyaltyProgramCustomerCount(id);
    if (customers > 0) throw LoyaltyProgramInUseException(customers);
    await (_db.delete(_db.loyaltyPrograms)..where((p) => p.id.equals(id))).go();
  }
  @override
  Stream<List<CustomerLoyaltyPoint>> watchAllCustomerPointsByProgram(int programId) {
    return (_db.select(_db.customerLoyaltyPoints)
          ..where((p) => p.programId.equals(programId)))
        .watch();
  }

  @override
  Future<List<LoyaltyTransaction>> getTransactions({
    int? programId,
    int? customerId,
    String? type,
  }) {
    final query = _db.select(_db.loyaltyTransactions);
    if (programId != null) query.where((t) => t.programId.equals(programId));
    if (customerId != null) query.where((t) => t.customerId.equals(customerId));
    if (type != null && type != 'all') query.where((t) => t.type.equals(type));
    query.orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    return query.get();
  }

  @override
  Future<void> adjustPoints({
    required int customerId,
    required int programId,
    required int points,
    String? notes,
  }) =>
      _db.adjustLoyaltyPointsManual(
        customerId: customerId,
        programId: programId,
        points: points,
        notes: notes,
      );
}