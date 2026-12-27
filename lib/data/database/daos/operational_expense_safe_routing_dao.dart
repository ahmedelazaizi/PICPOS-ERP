part of '../database.dart';

extension OperationalExpenseSafeRoutingDao on AppDatabase {
  Future<Safe?> _resolveOperationalExpenseSafe(int? safeId, int userId) async =>
      await cashMovementSafe(userId: userId, safeId: safeId) ??
      await userCashDrawer(userId) ??
      await getDefaultSafeByType('cash');
}
