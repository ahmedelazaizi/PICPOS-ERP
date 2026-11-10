// Payroll cost-centre / safe lookups split out of hr_payroll_dao.dart
// (file-size ratchet). Same AppDatabase extension pattern, no behaviour change.
part of '../database.dart';

extension HrPayrollLookupsDao on AppDatabase {
  /// مركزُ تكلفةٍ لكلّ قسم (‏قسم ⇒ مركز).
  Future<Map<int, int>> departmentCostCenters() async {
    final raw = await _hrpSetting('dept_cost_centers');
    if (raw == null || raw.isEmpty) return const {};
    try {
      final m = (jsonDecode(raw) as Map).cast<String, Object?>();
      return {
        for (final e in m.entries)
          if (int.tryParse(e.key) != null && e.value is num)
            int.parse(e.key): (e.value as num).toInt(),
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> saveDepartmentCostCenters(
    Map<int, int> map, {
    int? userId,
  }) async {
    await _hrpRequire(userId, PermissionCodes.hrPayrollEdit);
    await _hrpPutSetting(
      'dept_cost_centers',
      jsonEncode({for (final e in map.entries) '${e.key}': e.value}),
    );
  }

  /// مراكزُ التكلفة الفعّالة (معرّف، اسم).
  Future<List<(int, String)>> payrollCostCenterOptions() async => [
    for (final c
        in await (select(costCenters)
              ..where((c) => c.isActive.equals(true))
              ..orderBy([(c) => OrderingTerm.asc(c.code)]))
            .get())
      (c.id, '${c.code} — ${c.name}'),
  ];

  /// الخزائنُ والبنوكُ الفعّالة للصرف.
  Future<List<PayrollSafe>> payrollSafes() async => [
    for (final s
        in await (select(safes)
              ..where((s) => s.isActive.equals(true))
              ..orderBy([(s) => OrderingTerm.asc(s.id)]))
            .get())
      PayrollSafe(
        id: s.id,
        name: s.name,
        type: s.safeType,
        branchId: s.branchId,
      ),
  ];
}
