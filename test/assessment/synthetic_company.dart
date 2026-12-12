// ASM-1 (ق-11 / ش-1): مولِّد الشركة الاصطناعية الصغير لتقييم أثر رفض المنح
// المشروط. NOT a test file.
//
// قاعدة SQLite في الذاكرة ببنية الإنتاج الحقيقية (`AppDatabase.forTesting`
// تحت `LanHost`: الموجِّه الإنتاجي والوسيط الكامل)، ثم ما يفعله إقلاع الخادم
// (`grantMissingDefaultsOnce`: أدوار المخزن ومنح المصفوفة)، ثم بيانات
// اصطناعية مأخوذة من مواصفات الشركة الاصطناعية:
//  * فرعان (`فرع-1`، `فرع-2`)، ومستودعان (`مستودع-1`، `مستودع-2`)، وخزينتان
//    (`خزينة-1`، `خزينة-2`).
//  * مستخدمٌ لكلّ دورٍ مبذور (القوالب الـ11 وما سواها إن وُجد).
//  * مستخدمون بمنحٍ فرديّ: كامل (`allow` فوق دور الكاشير)، ومنع (`deny`)،
//    ومشروط صريح (دور مخصّص يضعه مدير العميل: نسخة من الكاشير/المحاسب مع
//    رمزٍ واحد مشروط)، ومستخدم بلا دور (صفٌّ قديم).
//  * منتجات وعملاء بأسماء اصطناعية ظاهرة.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

import '../helpers/empty_role.dart';
import '../helpers/lan_host_harness.dart';

/// سطرُ نتيجةٍ قصير يُجمع في ملف النتائج (`ASM1-n|...`).
void asmReport(String line) => stdout.writeln('ASM1-$line');

/// مستخدمٌ اصطناعي.
class SynthUser {
  SynthUser(this.id, this.username, this.password, this.label);
  final int id;
  final String username;
  final String password;

  /// اسم الدور أو وصف المنح الفردي.
  final String label;
}

class SyntheticCompany {
  SyntheticCompany._(this.host);

  final LanHost host;
  AppDatabase get db => host.db;
  late String base;

  late int branch1, branch2;
  late int warehouse1, warehouse2;
  late int safe1, safe2;

  /// الأدوار الموجودة بعد البذر وإقلاع الخادم (قبل أي دور اصطناعي).
  final seededRoles = <String, int>{};

  /// مستخدمٌ لكلّ دورٍ مبذور: اسم الدور → المستخدم.
  final byRole = <String, SynthUser>{};

  late SynthUser admin;
  late SynthUser fullGrant; // كاشير + منح فردي كامل لـ pos_expense
  late SynthUser denyGrant; // كاشير + منع فردي لـ sales_create
  late SynthUser condCashier; // دور مخصّص: كاشير + pos_expense مشروط
  late SynthUser condAccountant; // دور مخصّص: محاسب + accounting_journal مشروط
  late SynthUser noRole; // صفٌّ قديم بلا دور

  late int condCashierRole, condAccountantRole;
  final productIds = <int>[];
  final customerIds = <int>[];

  /// الجهاز المقترن (عميل على فرع-1)؛ كل جلسة تُفتح عليه.
  late LanDevice device;
  final _devices = <LanDevice>[];

  static const adminPw = 'Synth#Admin2026x';
  static const condCashierRoleName = 'كاشير بمنح مشروط (اصطناعي)';
  static const condAccountantRoleName = 'محاسب بقيد مشروط (اصطناعي)';
  static const deviceId = 'synth-b1';

  static Future<SyntheticCompany> build() async {
    ApprovalProofStore.resetForTesting();
    final host = await LanHost.start();
    final c = SyntheticCompany._(host);
    await c._seed();
    c.base = await host.serve();
    c.device = LanDevice(host.overHttp(c.base), deviceId, rolesFrom: host.db);
    c._devices.add(c.device);
    final offer = await host.issue(kind: 'client', branchId: c.branch1);
    final paired = await c.device.pair(offer.code);
    if (paired.status != 200) throw StateError('pair: $paired');
    return c;
  }

  Future<void> _seed() async {
    // ما يفعله إقلاع الخادم: أدوار المخزن + منح المصفوفة (مرة لكل مصفوفة).
    await RoleGrantPreflightService(db).grantMissingDefaultsOnce();
    // الضريبة الافتراضية صفر: البيع النموذجي هنا بلا ضريبة (ليس موضوع التقييم).
    await db.saveSettings({'pos_default_tax_rate': '0'});

    for (final r in await db.select(db.roles).get()) {
      seededRoles[r.name] = r.id;
    }

    branch1 = (await db.select(db.branches).get()).first.id;
    await (db.update(db.branches)..where((b) => b.id.equals(branch1)))
        .write(const BranchesCompanion(name: Value('فرع-1')));
    branch2 = await db.into(db.branches).insert(
        BranchesCompanion.insert(name: 'فرع-2', code: const Value('B2')));

    warehouse1 = (await db.getDefaultWarehouse())!.id;
    await (db.update(db.warehouses)..where((w) => w.id.equals(warehouse1)))
        .write(WarehousesCompanion(
            name: const Value('مستودع-1'), branchId: Value(branch1)));
    warehouse2 = await db.into(db.warehouses).insert(
        WarehousesCompanion.insert(name: 'مستودع-2', branchId: Value(branch2)));

    safe1 = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'خزينة-1', branchId: Value(branch1), isDefault: const Value(true)));
    safe2 = await db.into(db.safes).insert(
        SafesCompanion.insert(name: 'خزينة-2', branchId: Value(branch2)));

    await db.updateUserPassword(userId: 1, newPassword: adminPw);
    admin = SynthUser(1, 'admin', adminPw, 'مدير النظام');

    var n = 0;
    Future<SynthUser> user(String label, int roleId, List<int> branches) async {
      n++;
      final username = 'synth_u${n.toString().padLeft(2, '0')}';
      final password = 'Synth#User${n}x2026';
      final id = await db.createUser(
          username: username,
          password: password,
          displayName: 'مستخدم-${n.toString().padLeft(2, '0')}',
          roleId: roleId);
      await db.setUserBranchAccess(id, branches);
      return SynthUser(id, username, password, label);
    }

    // مستخدمٌ لكلّ دورٍ مبذور.
    final both = [branch1, branch2];
    for (final e in seededRoles.entries) {
      final wide = e.key == 'مدير النظام' || e.key == 'مدير فرع';
      byRole[e.key] = await user(e.key, e.value, wide ? both : [branch1]);
    }

    // منحٌ فرديّ كامل ومنعٌ فرديّ فوق دور الكاشير.
    final cashierRole = seededRoles['كاشير']!;
    fullGrant = await user('كاشير + منح فردي كامل pos_expense', cashierRole, [branch1]);
    await _userGrant(fullGrant.id, PermissionCodes.posExpense, 'allow');
    denyGrant = await user('كاشير + منع فردي sales_create', cashierRole, [branch1]);
    await _userGrant(denyGrant.id, 'sales_create', 'deny');

    // المنح المشروط الصريح: دورٌ مخصّص يضعه مدير العميل من شاشة المصفوفة.
    condCashierRole = await _copyRoleWithConditional(
        condCashierRoleName, cashierRole, PermissionCodes.posExpense);
    condCashier = await user('منح مشروط pos_expense', condCashierRole, [branch1]);
    condAccountantRole = await _copyRoleWithConditional(condAccountantRoleName,
        seededRoles['محاسب']!, PermissionCodes.accountingJournal);
    condAccountant = await user(
        'منح مشروط accounting_journal', condAccountantRole, [branch1]);

    // صفٌّ قديم بلا دور: يُنشأ بدور فارغ ثم يُنزع الدور بكتابة مباشرة.
    noRole = await user('بلا دور', await emptyRoleId(db), [branch1]);
    await stripRoleForLegacyRow(db, noRole.id);

    for (final (code, name, price, cost, tracked) in const [
      ('SYN-P01', 'صنف-اصطناعي-01', 10.0, 6.0, false),
      ('SYN-P02', 'صنف-اصطناعي-02', 25.0, 15.0, false),
      ('SYN-P03', 'صنف-اصطناعي-مخزني-03', 40.0, 24.0, true),
    ]) {
      productIds.add(await db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: name,
        salePrice: Value(price),
        costPrice: Value(cost),
        trackInventory: Value(tracked),
      )));
    }
    for (final name in const ['عميل-اصطناعي-01', 'عميل-اصطناعي-02']) {
      customerIds.add(await db.into(db.parties).insert(
          PartiesCompanion.insert(name: name, isCustomer: const Value(true))));
    }
  }

  Future<void> _userGrant(int userId, String code, String effect) =>
      db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: userId,
              branchId: const Value(0),
              permissionCode: code,
              effect: Value(effect)));

  /// نسخةٌ من دورٍ مبذور بكل منحه كاملةً، ورمزٌ واحد [conditionalCode] مشروط.
  Future<int> _copyRoleWithConditional(
      String name, int fromRoleId, String conditionalCode) async {
    final id = await db.into(db.roles).insert(RolesCompanion.insert(name: name));
    final perms = await db.getPermissionsForRole(fromRoleId);
    final all = await db.getAllPermissions();
    final cond = all.firstWhere((p) => p.code == conditionalCode);
    final ids = {for (final p in perms) p.id, cond.id}.toList();
    await db.setRolePermissions(id, ids,
        modes: {cond.id: PermissionCodes.grantConditional});
    return id;
  }

  /// القوالب الافتراضية الـ11 (مصفوفة منح الأدوار).
  static Set<String> get templateRoles => RoleGrantMatrix.knownRoleNames;

  /// جلسةٌ لمستخدم على الجهاز المقترن.
  Future<LanDevice> signIn(SynthUser u) async =>
      await signInOrNull(u) ?? (throw StateError('login refused: ${u.username}'));

  /// مثل [signIn] لكنه يعيد `null` إن رُفض الدخول (401/403).
  Future<LanDevice?> signInOrNull(SynthUser u) async {
    final d = LanDevice(host.overHttp(base), deviceId, rolesFrom: db)
      ..deviceToken = device.deviceToken;
    _devices.add(d);
    final r = await d.login(u.username, u.password);
    if (r.status == 401 || r.status == 403) return null;
    if (r.status != 200) throw StateError('login ${u.username}: $r');
    return d;
  }

  Future<void> close() async {
    for (final d in _devices) {
      await d.dispose();
    }
    _devices.clear();
    await host.close();
  }
}
