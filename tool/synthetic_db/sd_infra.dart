// بذور المرجعيات: مستخدمون/أدوار، فرع ثانٍ ومستودعه وخزائنه، سنوات مالية سابقة، إعدادات.
// هذه هي «بذور المرجعيات» المسموح فيها بإدراج مباشر؛ كل الحركات بعدها عبر الخدمات.
// ignore_for_file: avoid_print
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:picpos_erp/data/database/database.dart';

import 'sd_core.dart';
import 'sd_names.dart';
import 'sd_state.dart';
import 'sd_world.dart';

Future<void> seedInfrastructure(SynthWorld w, SynthState s, SimCalendar cal) async {
  final db = w.db;
  final rng = s.rng.fork('infra');

  // ── الفروع والمستودعات ─────────────────────────────────────────────
  final b1 = (await db.select(db.branches).get()).first.id;
  final wh1 = (await db.getDefaultWarehouse())!.id;
  await (db.update(db.branches)..where((b) => b.id.equals(b1))).write(const BranchesCompanion(code: Value('B1')));
  final b2 = await db.createBranch(name: 'فرع المدينة', code: 'B2', address: 'شارع المدينة', phone: fakePhone(rng));
  final wh2 = await db.createWarehouseForBranch(name: 'مخزن فرع المدينة', branchId: b2, isDefault: true);

  // خزائن الفرع 1 المبذورة بلا فرع: نربطها بالفرع 1 ثم ننشئ خزائن الفرع 2.
  final seeded = await db.select(db.safes).get();
  int idOf(String type) => seeded.firstWhere((x) => x.safeType == type && x.name != 'الصندوق الرئيسي').id;
  final central = seeded.firstWhere((x) => x.name == 'الصندوق الرئيسي').id;
  final c1 = idOf('cash'), k1 = idOf('bank'), l1 = idOf('click');
  for (final id in [c1, k1, l1]) {
    await (db.update(db.safes)..where((x) => x.id.equals(id))).write(SafesCompanion(branchId: Value(b1)));
  }
  Future<int> mkSafe(String name, String type, {String? bank}) => db.into(db.safes).insert(SafesCompanion.insert(
        name: name,
        safeType: Value(type),
        bankName: Value(bank),
        branchId: Value(b2),
        isDefault: const Value(true),
      ));
  final c2 = await mkSafe('صندوق كاشير فرع المدينة', 'cash');
  final k2 = await mkSafe('الحساب البنكي - فرع المدينة', 'bank', bank: 'بنك اصطناعي');
  final l2 = await mkSafe('كليك - فرع المدينة', 'click');

  s.centralSafe = central;
  s.branches
    ..add(SBranch(id: b1, warehouseId: wh1, cashSafe: c1, bankSafe: k1, clickSafe: l1, share: 0.64))
    ..add(SBranch(id: b2, warehouseId: wh2, cashSafe: c2, bankSafe: k2, clickSafe: l2, share: 0.36));

  // ── الأدوار والمستخدمون ─────────────────────────────────────────────
  final cashierRole = await db.into(db.roles).insert(RolesCompanion.insert(name: 'كاشير اصطناعي (كل صلاحيات البيع)', isSystemRole: const Value(false)));
  await w.grantAllSalesPerms(cashierRole);
  var n = 0;
  Future<int> mkUser(String uname, String display, int role, {int? branch}) async {
    n++;
    final id = await db.createUser(username: uname, password: 'Syn!${rng.range(100000, 999999)}-$n', displayName: display, roleId: role);
    if (branch != null) {
      await db.into(db.userBranchAccess).insert(UserBranchAccessCompanion.insert(userId: id, branchId: branch));
    }
    return id;
  }

  for (final b in s.branches) {
    for (var i = 1; i <= 2; i++) {
      b.cashiers.add(await mkUser('cashier_b${b.id}_$i', personName(rng), cashierRole, branch: b.id));
    }
  }
  s.accountantId = await mkUser('accountant1', personName(rng, female: true), 4);
  await mkUser('storekeeper1', personName(rng, female: false), 3, branch: b1);

  // ── السنوات المالية السابقة (الحالية مبذورة) ──────────────────────────
  final today = DateTime.now();
  final current = await (db.select(db.fiscalYears)..where((f) => f.isCurrent.equals(true))).getSingle();
  for (var y = cal.start.year; y < today.year; y++) {
    final id = await db.createFiscalYear(name: 'السنة المالية $y', startDate: DateTime(y, 1, 1), endDate: DateTime(y, 12, 31));
    await db.generatePeriodsForYear(id, DateTime(y, 1, 1), DateTime(y, 12, 31));
  }
  // createFiscalYear جعلت الأخيرة «حالية»؛ نعيد الحالية المبذورة (سنة اليوم).
  await db.customUpdate('UPDATE fiscal_years SET is_current = 0');
  await db.customUpdate('UPDATE fiscal_years SET is_current = 1 WHERE id = ?', variables: [Variable<int>(current.id)]);

  // ── إعدادات تشغيلية ─────────────────────────────────────────────────
  Future<void> setting(String k, String v) => db.into(db.settings).insertOnConflictUpdate(SettingsCompanion.insert(key: k, value: Value(v)));
  await setting('company_name', 'متجر اصطناعي للاختبار');
  await setting('credit_limit_policy', 'block');
  // P3-أ (و-2): الافتراضي locked يرفض إلغاء/تعديل فواتير المبيعات. المولّد يحاكي
  // بياناتٍ تاريخية سابقة للسياسة (سيناريوات إلغاء مقصودة) فيفتحها صراحةً؛ لا
  // يمسّ بقية سلوكه ولا يغيّر الافتراضي في المنتج.
  await setting('invoice_edit_policy', 'open');
  s.bump('users', n);
}
