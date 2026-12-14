// SEC-1: الصلاحيات والإعدادات على المضيف، ضد الموجِّه الإنتاجي والوسيط الكامل.
//
//  (1) ن-18: «بلا دور = بلا صلاحيات»: مرفوضٌ قراءةً وفعلاً على المضيف وعلى سطح
//      المكتب، ولو حمل صفَّ منحٍ فرديّ أو إثباتَ موافقة؛ وإنشاؤه مرفوض.
//  (2) ن-13/ن-15/ن-46: الإثباتُ الموقَّع يقوم مقام المنح المشروط فقط: لغير
//      الممنوح يُرفض ولا يُستهلك، للمشروط يُقبل مرّةً واحدة، وللممنوح كاملاً
//      لا حاجة.
//  (3) ن-14: كلُّ مجموعةِ إعداداتٍ حسّاسة: رفضٌ بلا رمزها، مرورٌ به، وسطرُ
//      تدقيقٍ بالقيمتين.
//  (4) ق-6: سجلُّ النشاط المدفوع يحمل هويّةَ الجلسة لا ادّعاءَ الجسم.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;

import 'package:picpos_erp/core/auth/user_role_required.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/permission_grant_mode.dart';
import 'package:picpos_erp/data/repositories/auth_repository_impl.dart';
import 'package:picpos_erp/services/api/activity_log_identity.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/api/sensitive_settings_guard.dart';
import 'package:picpos_erp/services/api/server_price_discount_guard.dart';

import '../helpers/lan_host_harness.dart';

const _expense = 'pos_expense';
const _allow = PermissionCodes.grantAllow;
const _cond = PermissionCodes.grantConditional;

void main() {
  late LanHost host;
  late HostFixture fx;
  late LanDevice dev;
  late int plainRoleId;
  late int approverId;
  final devices = <LanDevice>[];

  Future<void> setRole(int roleId, Map<String, String> grants) async {
    final perms = await host.db.getAllPermissions();
    final modes = {
      for (final p in perms)
        if (grants.containsKey(p.code)) p.id: grants[p.code]!,
    };
    expect(modes.length, grants.length, reason: 'unknown code in $grants');
    await host.db.setRolePermissions(roleId, modes.keys.toList(), modes: modes);
  }

  Future<int> roleWith(String name, Map<String, String> grants) async {
    final id = await host.db
        .into(host.db.roles)
        .insert(RolesCompanion.insert(name: name));
    await setRole(id, grants);
    return id;
  }

  Future<int> user(String name, String password, int roleId) async {
    final id = await host.db.createUser(
        username: name, password: password, displayName: name, roleId: roleId);
    await host.db.setUserBranchAccess(id, [fx.branch2]);
    return id;
  }

  Future<LanDevice> signIn(String name, String password) async {
    final d = LanDevice(host.direct, 'c-b2', rolesFrom: host.db)
      ..deviceToken = dev.deviceToken;
    devices.add(d);
    final r = await d.login(name, password);
    expect(r.status, 200, reason: 'login $name: $r');
    return d;
  }

  String proofFor(int requesterId, {String permission = _expense}) =>
      ApprovalProof.mint(
        permission: permission,
        requesterId: requesterId,
        approverId: approverId,
        deviceId: 'c-b2',
      )!;

  Future<ApiResp> expense(LanDevice d, String gid,
          {String? proof, String idem = 'idem-1'}) =>
      d.transport(
        'POST',
        '/api/expenses',
        {
          ...d.headers(),
          'x-idempotency-key': idem,
          'x-approval-proof': ?proof,
        },
        jsonEncode({'amount': 40, 'category': 'sec1', 'globalId': gid}),
      );

  Future<List<ActivityLog>> logs(String action) =>
      (host.db.select(host.db.activityLogs)
            ..where((l) => l.action.equals(action)))
          .get();

  Future<bool> consumed(String proof) async =>
      await ApprovalProofStore.fingerprintOf(
              host.db, ApprovalProof.parse(proof)!.nonce) !=
          null;

  shelf.Request fake(String method, int userId, {String? proof}) =>
      shelf.Request(
        method,
        Uri.parse('http://lan.test/api/expenses'),
        headers: {'x-idempotency-key': 'k-fake', 'x-approval-proof': ?proof},
        context: {ApiUserCtx.userIdKey: userId, 'lanDeviceId': 'c-b2'},
      );

  setUp(() async {
    ApprovalProofStore.resetForTesting();
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    dev = LanDevice(host.direct, 'c-b2', rolesFrom: host.db);
    devices.add(dev);
    final offer = await host.issue(kind: 'client', branchId: fx.branch2);
    expect((await dev.pair(offer.code)).status, 200);
    plainRoleId = (await (host.db.select(host.db.roles)
              ..where((r) => r.name.equals('موظف فرع (test)')))
            .getSingle())
        .id;
    final approverRole = await roleWith('معتمد SEC-1 (test)', {
      _expense: _allow,
      PermissionCodes.posDiscount: _allow,
    });
    approverId = await user('sec1appr', 'Appr#Sec1Strong1', approverRole);
  });

  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  group('ن-18: بلا دور = بلا صلاحيات', () {
    late int legacyId;
    const legacyPw = 'Legacy#NoRole12';

    setUp(() async {
      // صفٌّ قديم بلا دور: لا يُنشأ اليوم إلا بكتابةٍ مباشرة في القاعدة.
      legacyId = await user('norole', legacyPw, plainRoleId);
      await (host.db.update(host.db.users)..where((u) => u.id.equals(legacyId)))
          .write(const UsersCompanion(roleId: Value(null)));
    });

    test('سطح المكتب: لا رمز ولا نمط منح، لكل الرموز', () async {
      expect(await host.db.getUserPermissionCodes(legacyId), isEmpty);
      for (final p in await host.db.getAllPermissions()) {
        expect(await host.db.userHasPermission(legacyId, p.code), isFalse,
            reason: p.code);
        expect(await host.db.userGrantMode(legacyId, p.code), kGrantModeNone,
            reason: p.code);
        expect(
            await host.db.userHasUnconditionalPermission(legacyId, p.code),
            isFalse,
            reason: p.code);
      }
    });

    test('صفُّ منحٍ فرديّ لا يقوم مقام الدور: المستخدم بلا دور يبقى بلا شيء',
        () async {
      await host.db.into(host.db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: legacyId,
              branchId: const Value(0),
              permissionCode: _expense,
              effect: const Value('allow')));
      expect(await host.db.userHasPermission(legacyId, _expense), isFalse);
      expect(await host.db.userHasPermission(legacyId, _expense,
          branchId: fx.branch2), isFalse);
      expect(await host.db.getUserPermissionCodes(legacyId), isEmpty);
      expect(await host.db.userGrantMode(legacyId, _expense), kGrantModeNone);
      // وصاحبُ الدور يكسب الصفَّ نفسه (الصفُّ يُضاف فوق دور).
      await host.db.into(host.db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: fx.cashierB2Id,
              branchId: const Value(0),
              permissionCode: _expense,
              effect: const Value('allow')));
      expect(await host.db.userHasPermission(fx.cashierB2Id, _expense), isTrue);
      expect(await host.db.userGrantMode(fx.cashierB2Id, _expense), _allow);
    });

    test('المضيف: مرفوضٌ قراءةً وفعلاً، ولو بإثباتٍ صحيح، والإثبات لا يُستهلك',
        () async {
      final proof = proofFor(legacyId);
      for (final method in ['GET', 'POST', 'PUT', 'DELETE']) {
        final denied = await ApiUserCtx.requirePermission(
            fake(method, legacyId, proof: proof), host.db, _expense);
        expect(denied?.statusCode, 403, reason: method);
      }
      expect(await consumed(proof), isFalse);
      expect(await logs(ApprovalProofStore.useAction), isEmpty);
    });

    test('المضيف عبر HTTP: الدخول إن نجح لا يفتح فعلاً ولا إعداداً', () async {
      final d = LanDevice(host.direct, 'c-b2', rolesFrom: host.db)
        ..deviceToken = dev.deviceToken;
      devices.add(d);
      final login = await d.login('norole', legacyPw);
      if (login.status != 200) {
        expect(login.status, anyOf(401, 403), reason: '$login');
        return;
      }
      final spend = await expense(d, 'gid-norole', proof: proofFor(legacyId));
      expect(spend.status, 403, reason: '$spend');
      final settings = await d.post('/api/settings', {'sec1_probe': '1'});
      expect(settings.status, 403, reason: '$settings');
      expect(await host.db.getSettingValue('sec1_probe'), isNull);
      final rows = await (host.db.select(host.db.safeTransactions)
            ..where((t) => t.globalId.equals('gid-norole')))
          .get();
      expect(rows, isEmpty);
    });

    test('إنشاء مستخدم بلا دور مرفوض عبر الواجهة البرمجية، ولا صفَّ يُكتب',
        () async {
      final admin = await signIn('admin', kHostAdminPw);
      final before = (await host.db.select(host.db.users).get()).length;
      final bodies = <Map<String, Object?>>[
        {},
        {'roleId': null},
        {'roleId': 0},
        {'roleId': 987654},
      ];
      for (var i = 0; i < bodies.length; i++) {
        final r = await admin.post('/api/users', {
          'username': 'sec1new$i',
          'password': 'New#User${i}Strong',
          'displayName': 'New $i',
          ...bodies[i],
        });
        expect([r.status, r.code], [400, 'role_required'], reason: '$r');
      }
      expect((await host.db.select(host.db.users).get()).length, before);

      final ok = await admin.post('/api/users', {
        'username': 'sec1withrole',
        'password': 'With#Role1Strong',
        'displayName': 'With role',
        'roleId': plainRoleId,
      });
      expect(ok.status, 200, reason: '$ok');
      final created = await host.db.getUserByUsername('sec1withrole');
      expect(created?.user.roleId, plainRoleId);
    });

    test('نزع الدور مرفوض عبر الواجهة البرمجية، ومنه دور مدير النظام الأصلي',
        () async {
      final admin = await signIn('admin', kHostAdminPw);
      final adminRole =
          (await host.db.getUserById(1))!.user.roleId;
      for (final target in [fx.acctId, 1]) {
        final roleBefore = (await host.db.getUserById(target))!.user.roleId;
        for (final value in <Object?>[null, 0, 987654]) {
          final r = await admin.put('/api/users/$target', {'roleId': value});
          expect(r.status, anyOf(400, 403), reason: 'user $target → $value: $r');
          expect((await host.db.getUserById(target))!.user.roleId, roleBefore,
              reason: 'user $target → $value');
        }
      }
      final strip = await admin.put('/api/users/${fx.acctId}', {'roleId': null});
      expect([strip.status, strip.code], [400, 'role_required']);
      expect((await host.db.getUserById(1))!.user.roleId, adminRole);
      expect(adminRole, isNotNull);
    });

    test('المستودع المحلي يرفض الإنشاء بلا دور ونزعَ الدور', () async {
      final before = (await host.db.select(host.db.users).get()).length;
      await expectLater(
          host.db.createUser(
              username: 'daonorole',
              password: 'Dao#NoRole1Strong',
              displayName: 'x'),
          throwsA(isA<UserRoleRequiredException>()));
      await expectLater(
          host.db.createUser(
              username: 'daozero',
              password: 'Dao#Zero1Strong',
              displayName: 'x',
              roleId: 0),
          throwsA(isA<UserRoleRequiredException>()));
      expect((await host.db.select(host.db.users).get()).length, before);

      final role = (await host.db.getUserById(fx.acctId))!.user.roleId;
      await expectLater(host.db.assignRoleToUser(fx.acctId, null),
          throwsA(isA<UserRoleRequiredException>()));
      // الـDAO لا ينزع الدور أبداً: حفظٌ بلا دور يُبقي الدورَ القائم.
      await host.db.updateUserInfo(userId: fx.acctId, displayName: 'Accountant');
      expect((await host.db.getUserById(fx.acctId))!.user.roleId, role);
      // والمستودع (مسار سطح المكتب) يرفضه صراحةً.
      final repo = AuthRepositoryImpl(host.db);
      await expectLater(
          repo.updateUserInfo(userId: fx.acctId, displayName: 'Accountant'),
          throwsA(isA<UserRoleRequiredException>()));
      await expectLater(repo.assignRoleToUser(fx.acctId, null),
          throwsA(isA<UserRoleRequiredException>()));
      expect((await host.db.getUserById(fx.acctId))!.user.roleId, role);

      // من هو بلا دور سلفاً يُعدَّل اسمُه ويبقى بلا دور وبلا صلاحيات.
      await host.db.updateUserInfo(userId: legacyId, displayName: 'renamed');
      expect((await host.db.getUserById(legacyId))!.user.roleId, isNull);
      expect(await host.db.getUserPermissionCodes(legacyId), isEmpty);
    });
  });

  group('ن-13/ن-46: الإثبات للمنح المشروط فقط (البوابة العامة)', () {
    test('لغير الممنوح: يُرفض ولا يُستهلك، ثم يعمل الإثبات نفسه بعد منحٍ مشروط',
        () async {
      final d = await signIn('b2cashier', HostFixture.b2Pw);
      final proof = proofFor(fx.cashierB2Id);

      final refused = await expense(d, 'gid-none', proof: proof, idem: 'k-1');
      expect(refused.status, 403, reason: '$refused');
      expect(refused.body, contains('lacks permission: $_expense'));
      expect(refused.code, isNull, reason: 'لا رمز موافقة: لم تُستشر البوابة');
      expect(await consumed(proof), isFalse);
      expect(await logs(ApprovalProofStore.useAction), isEmpty);
      expect(
          await (host.db.select(host.db.safeTransactions)
                ..where((t) => t.globalId.equals('gid-none')))
              .get(),
          isEmpty);

      // الدليلُ على أنه لم يُستهلك: الإثبات نفسه يعمل حين يصير المنح مشروطاً.
      await setRole(plainRoleId, {_expense: _cond});
      final ok = await expense(d, 'gid-none', proof: proof, idem: 'k-1');
      expect(ok.status, 200, reason: '$ok');
      expect(await consumed(proof), isTrue);
    });

    test('للمشروط: بلا إثبات approval_required، وبه يُقبل مرّةً واحدة', () async {
      await setRole(plainRoleId, {_expense: _cond});
      final d = await signIn('b2cashier', HostFixture.b2Pw);

      final bare = await expense(d, 'gid-c0');
      expect([bare.status, bare.code], [403, 'approval_required']);

      final proof = proofFor(fx.cashierB2Id);
      final first = await expense(d, 'gid-c1', proof: proof, idem: 'k-1');
      expect(first.status, 200, reason: '$first');
      expect(await logs(ApprovalProofStore.useAction), hasLength(1));

      final second = await expense(d, 'gid-c2', proof: proof, idem: 'k-2');
      expect([second.status, second.code], [403, 'approval_already_used']);
      expect(
          await (host.db.select(host.db.safeTransactions)
                ..where((t) => t.globalId.equals('gid-c2')))
              .get(),
          isEmpty);
    });

    test('للممنوح كاملاً: لا حاجة لإثبات، والإثبات المرفق لا يُستهلك', () async {
      await setRole(plainRoleId, {_expense: _allow});
      final d = await signIn('b2cashier', HostFixture.b2Pw);
      final plain = await expense(d, 'gid-a1', idem: 'k-1');
      expect(plain.status, 200, reason: '$plain');

      final proof = proofFor(fx.cashierB2Id);
      final withProof = await expense(d, 'gid-a2', proof: proof, idem: 'k-2');
      expect(withProof.status, 200, reason: '$withProof');
      expect(await consumed(proof), isFalse);
    });

    test('القراءة لغير الممنوح مرفوضة ولو بإثبات، والإثبات لا يُستهلك', () async {
      final proof = proofFor(fx.cashierB2Id);
      final denied = await ApiUserCtx.requirePermission(
          fake('GET', fx.cashierB2Id, proof: proof), host.db, _expense);
      expect(denied?.statusCode, 403);
      expect(await consumed(proof), isFalse);
    });
  });

  group('ن-46: حارس السعر والخصم (denyUnlessApproved)', () {
    const discount = PermissionCodes.posDiscount;
    final violations = [
      const GuardViolation(
        GuardViolationKind.discountNotPermitted,
        'الخصم يحتاج صلاحية',
        requiredPermission: discount,
      ),
    ];

    test('لغير الممنوح: المخالفة تبقى والإثبات لا يُستهلك', () async {
      final proof = proofFor(fx.cashierB2Id, permission: discount);
      final res = await denyUnlessApproved(
          fake('POST', fx.cashierB2Id, proof: proof),
          host.db,
          fx.cashierB2Id,
          {'invoiceNumber': 'SEC1-1'},
          violations);
      expect(res?.statusCode, 403);
      expect((jsonDecode(await res!.readAsString()) as Map)['code'],
          'price_discount_policy_violation');
      expect(await consumed(proof), isFalse);
    });

    test('للمشروط: الإثبات يُسقط المخالفة ويُستهلك', () async {
      await setRole(plainRoleId, {discount: _cond});
      final proof = proofFor(fx.cashierB2Id, permission: discount);
      final res = await denyUnlessApproved(
          fake('POST', fx.cashierB2Id, proof: proof),
          host.db,
          fx.cashierB2Id,
          {'invoiceNumber': 'SEC1-2'},
          violations);
      expect(res, isNull);
      expect(await consumed(proof), isTrue);
    });

    test('للممنوح كاملاً فوق سقفه: الإثبات يُسقط مخالفة السقف', () async {
      await setRole(plainRoleId, {discount: _allow});
      final proof = proofFor(fx.cashierB2Id, permission: discount);
      final res = await denyUnlessApproved(
          fake('POST', fx.cashierB2Id, proof: proof),
          host.db,
          fx.cashierB2Id,
          {'invoiceNumber': 'SEC1-3'},
          const [
            GuardViolation(
              GuardViolationKind.invoiceDiscountOverCap,
              'خصم الفاتورة يتجاوز الحد',
              requiredPermission: discount,
            ),
          ]);
      expect(res, isNull);
      expect(await consumed(proof), isTrue);
    });
  });

  group('ن-14: الإعدادات الحساسة', () {
    late int settingsRole;
    late int setterId;
    late LanDevice setter;

    setUp(() async {
      settingsRole =
          await roleWith('إعدادات فقط (test)', {PermissionCodes.settingsEdit: _allow});
      setterId = await user('sec1setter', 'Setter#Sec1Strong', settingsRole);
      setter = await signIn('sec1setter', 'Setter#Sec1Strong');
    });

    // المجموعة → (مفتاح ممثِّل، القيمة القائمة، القيمة الجديدة).
    const cases = <String, (String, String, String)>{
      'tax': ('pos_default_tax_rate', '16', '5'),
      'currency': ('system_currency', 'JOD', 'USD'),
      'sale_policy': ('pos_manual_discount_cap', '10', '90'),
      'credit_policy': ('credit_limit_policy', 'block', 'off'),
      // SEC-3: يشترط نطاقَ الشركة أيضاً — يُختبر في sec3_scale_delivery_roles_test.
      'scale_barcode': ('scale_weight_prefix', '21', '27'),
      // LITE-2b: مفاتيحُها محجوبةٌ أيضاً عبر API (تهبط ولا تصعد)؛ يُختبر في
      // unit/lite2b_einvoice_obligation_test.dart.
      'einvoice_obligation': ('einvoice_obligation_status', 'not_obliged', 'registered'),
    };

    test('كل مجموعة في الجدول لها حالة اختبار', () {
      expect({for (final g in kSensitiveSettingGroups) g.name}, cases.keys.toSet());
      for (final g in kSensitiveSettingGroups) {
        expect(g.keys, contains(cases[g.name]!.$1));
      }
    });

    for (final entry in cases.entries.where((e) =>
        e.key != 'scale_barcode' && e.key != 'einvoice_obligation')) {
      final (key, oldValue, newValue) = entry.value;
      test('${entry.key}: رفضٌ بلا الرمز، مرورٌ به، وسطرُ تدقيقٍ بالقيمتين',
          () async {
        final group =
            kSensitiveSettingGroups.firstWhere((g) => g.name == entry.key);
        await host.db.saveSettings({key: oldValue});

        // (1) settings_edit وحدها: المفتاح يُحجب والباقي يُحفظ.
        final denied = await setter
            .post('/api/settings', {key: newValue, 'sec1_plain_key': 'v1'});
        expect(denied.status, 200, reason: '$denied');
        expect(denied.json['blocked'], contains(key));
        expect((denied.json['permissionDenied'] as Map)[key], group.permission);
        expect(await host.db.getSettingValue(key), oldValue);
        expect(await host.db.getSettingValue('sec1_plain_key'), 'v1');
        final deniedRows = await logs('settings_change_denied');
        expect(deniedRows, hasLength(1));
        expect(deniedRows.single.userId, setterId);
        expect(deniedRows.single.oldValue, oldValue);
        expect(deniedRows.single.newValue, newValue);
        expect(deniedRows.single.description, contains(key));
        expect(await logs('settings_change'), isEmpty);

        // (2) إعادةُ إرسال القيمة القائمة لا تتطلّب شيئاً.
        final same = await setter.post('/api/settings', {key: oldValue});
        expect(same.status, 200);
        expect(same.json.containsKey('blocked'), isFalse);
        expect(await logs('settings_change_denied'), hasLength(1));

        // (3) المنحُ المشروط لا يكفي.
        await setRole(settingsRole,
            {PermissionCodes.settingsEdit: _allow, group.permission: _cond});
        final cond = await setter.post('/api/settings', {key: newValue});
        expect(cond.json['blocked'], contains(key));
        expect(await host.db.getSettingValue(key), oldValue);

        // (4) بالرمز منحاً كاملاً: يُحفظ ويُدقَّق بالقيمتين.
        await setRole(settingsRole,
            {PermissionCodes.settingsEdit: _allow, group.permission: _allow});
        final ok = await setter.post('/api/settings', {key: newValue});
        expect(ok.status, 200, reason: '$ok');
        expect(ok.json.containsKey('blocked'), isFalse);
        expect(await host.db.getSettingValue(key), newValue);
        final applied = await logs('settings_change');
        expect(applied, hasLength(1));
        expect(applied.single.userId, setterId);
        expect(applied.single.oldValue, oldValue);
        expect(applied.single.newValue, newValue);
        expect(applied.single.description, contains(key));
      });
    }

    test('كل مفتاح حسّاس محجوبٌ عمّن يملك settings_edit وحدها', () async {
      final all = {
        for (final g in kSensitiveSettingGroups)
          for (final k in g.keys)
            // LITE-2b: مفاتيحُ الفوترة تُحجب قبل الفرز (لا سطرَ رفضٍ حسّاس).
            if (g.name != 'einvoice_obligation') k: 'sec1-changed',
      };
      final r = await setter.post('/api/settings', all);
      expect(r.status, 200, reason: '$r');
      expect((r.json['blocked'] as List).toSet(), all.keys.toSet());
      for (final k in all.keys) {
        expect(await host.db.getSettingValue(k), isNot('sec1-changed'),
            reason: k);
      }
      expect(await logs('settings_change_denied'), hasLength(all.length));
    });

    test('الأسرار تُخفى في التدقيق، والقيم العادية تُكتب كما هي', () {
      expect(maskSettingAuditValue('admin_password_hash', 'h'), '***');
      expect(maskSettingAuditValue('smtp_password', 'p'), '***');
      expect(maskSettingAuditValue('whatsapp_token', 't'), '***');
      expect(maskSettingAuditValue('pos_default_tax_rate', '16'), '16');
      expect(maskSettingAuditValue('system_currency', null), isNull);
      expect(settingValueChanged('16', '16.0'), isFalse);
      expect(settingValueChanged('16', '5'), isTrue);
      expect(settingValueChanged(null, '5'), isTrue);
    });
  });

  group('ق-6: سجل النشاط يحمل هويّة الجلسة', () {
    Future<ActivityLog> row(String gid) => (host.db.select(host.db.activityLogs)
          ..where((l) => l.globalId.equals(gid)))
        .getSingle();

    Map<String, Object?> body(String gid, {int? userId, String? userName}) => {
          'globalId': gid,
          'userId': ?userId,
          'userName': ?userName,
          'action': 'void_invoice',
          'entityType': 'sales_invoice',
          'description': 'sec1 log',
        };

    test('ادّعاءُ مستخدمٍ آخر لا يصير فاعلاً: الفاعل صاحبُ الجلسة', () async {
      final d = await signIn('b2cashier', HostFixture.b2Pw);
      final r = await d.post('/api/activity-logs/push',
          body('al-forged', userId: fx.mgrId, userName: 'Manager'));
      expect(r.status, 200, reason: '$r');
      final stored = await row('al-forged');
      expect(stored.userId, fx.cashierB2Id);
      expect(stored.userName, 'B2');
      expect(stored.description, contains(kActivityLogClaimMarker));
      expect(stored.description, contains('#${fx.mgrId}'));
      expect(stored.description, contains('Manager'));
    });

    test('ادّعاءٌ يطابق الجلسة يُحفظ بلا وسم', () async {
      final d = await signIn('b2cashier', HostFixture.b2Pw);
      final r = await d.post('/api/activity-logs/push',
          body('al-own', userId: fx.cashierB2Id, userName: 'B2'));
      expect(r.status, 200, reason: '$r');
      final stored = await row('al-own');
      expect(stored.userId, fx.cashierB2Id);
      expect(stored.description, 'sec1 log');
    });

    test('بلا جلسة: السطر يُوسَم بأنّ هويّته غير موثَّقة', () async {
      final r = await dev.post('/api/activity-logs/push',
          body('al-nosession', userId: fx.mgrId, userName: 'Manager'),
          withSession: false);
      expect(r.status, 200, reason: '$r');
      final stored = await row('al-nosession');
      expect(stored.description, contains(kActivityLogNoSessionMarker));
    });
  });
}
