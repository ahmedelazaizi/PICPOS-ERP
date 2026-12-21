// لقطةُ العقد (WIZ-0): تحمي ما تكتبه مسودّةُ الإعداد الأول من الانزلاق أثناء
// إعادة تصميم الواجهة. لكل مسارٍ مسودّةٌ ثابتةٌ (بلا تواريخ ولا معرّفات عشوائية)
// تُلتقط منها:
//   • `FirstRunDraft.toJson()` للمسارات الثلاثة،
//   • `toSetupDraft(...)` للمستقلّ،
//   • `buildServerSetupInput(...)` للسيرفر الرئيسيّ،
// وتُقارَن حرفاً بـ`contract_snapshot_reference.json`.
//
// توليد المرجع (صريحٌ فقط، ولا يُكتب افتراضياً أبداً):
//   UPDATE_CONTRACT_SNAPSHOT=1 flutter test test/unit/first_run/first_run_contract_snapshot_test.dart
//
// كلماتُ المرور قيمٌ اختباريّةٌ ثابتة، وتُحجَب في المرجع بوسمٍ يدلّ على مصدرها
// (فيُكتشف تبديلُ حقلٍ بآخر دون أن تظهر القيمة).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_currency.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_finish.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_finish_server.dart';
import 'package:picpos_erp/presentation/screens/setup_wizard/setup_finish_runner.dart';
import 'package:picpos_erp/services/setup/server_setup_writer.dart';

const _referencePath = 'test/unit/first_run/contract_snapshot_reference.json';

const _adminPw = 'Test#1234';
const _devPw = 'Test#5678';
const _userPw1 = 'Test#9001';
const _userPw2 = 'Test#9002';

const _labels = {
  _adminPw: '<secret:admin>',
  _devPw: '<secret:developer>',
  _userPw1: '<secret:user1>',
  _userPw2: '<secret:user2>',
};

String? _mask(String? v) {
  if (v == null) return null;
  if (v.isEmpty) return '<empty>';
  return _labels[v] ?? '<unexpected-secret-value>';
}

const _secrets = FirstRunSecrets(
  adminPassword: _adminPw,
  adminPasswordConfirm: _adminPw,
  developerPassword: _devPw,
  developerPasswordConfirm: _devPw,
  userPasswords: {1: _userPw1, 2: _userPw2},
);

FirstRunDraft _standalone() => const FirstRunDraft(
      draftId: 'snap-standalone',
      step: 4,
      maxStep: 5,
      pack: FirstRunPack.restaurant,
      companyName: 'شركة الاختبار',
      companyNameEn: 'Test Co',
      companyPhone: '0790000000',
      companyAddress: 'عمّان',
      taxNumber: '123456',
      commercialRegister: 'CR-1',
      currency: 'JOD',
      vatEnabled: true,
      vatRate: 16,
      vatRateTouched: true,
      pricesIncludeTax: false,
      eInvoice: FirstRunEInvoice.jordan,
      eInvoiceTouched: true,
      fiscalYear: 2026,
      branchName: 'الرئيسي',
      branchCode: 'HQ',
      branchAddress: 'شارع الاختبار',
      warehouseName: 'المخزن',
      cashBoxName: 'الصندوق',
      tablesCount: '8',
      serviceType: FirstRunServiceType.takeawayDelivery,
      touchMode: true,
    );

FirstRunDraft _hq() => const FirstRunDraft(
      draftId: 'snap-hq',
      path: FirstRunPath.hq,
      step: 6,
      maxStep: 7,
      pack: FirstRunPack.full,
      companyName: 'مقرّ الاختبار',
      companyNameEn: 'Test HQ',
      companyPhone: '0650000000',
      companyAddress: 'إربد',
      taxNumber: '654321',
      commercialRegister: 'CR-2',
      currency: 'EGP',
      vatEnabled: true,
      vatRate: 14,
      vatRateTouched: true,
      pricesIncludeTax: true,
      eInvoice: FirstRunEInvoice.egypt,
      eInvoiceTouched: true,
      fiscalYear: 2027,
      branchName: 'المقرّ',
      branchCode: 'HQ',
      branchAddress: 'المركز',
      warehouseName: 'مخزن المقرّ',
      tablesCount: '5',
      serviceType: FirstRunServiceType.tablesOnly,
      pgHost: 'db.local',
      pgPort: '5433',
      pgDatabase: 'picpos_test',
      pgUser: 'pguser',
      branches: [
        FirstRunBranchRow(code: ' AMM ', name: 'عمّان'),
        FirstRunBranchRow(code: 'IRB', name: 'إربد'),
      ],
      hqUsers: [
        FirstRunUserRow(
          name: 'أمين الصندوق',
          username: 'cashier1',
          roleId: 2,
          scope: 'AMM',
          rowId: 1,
          roleName: 'Cashier',
        ),
        FirstRunUserRow(
          name: 'المحاسب',
          username: 'acct1',
          roleId: 3,
          scope: 'ALL',
          rowId: 2,
          roleName: 'Accountant',
          forceChange: false,
        ),
      ],
      offlineDays: 3,
    );

FirstRunDraft _branch() => const FirstRunDraft(
      draftId: 'snap-branch',
      path: FirstRunPath.branch,
      step: 5,
      maxStep: 6,
      companyName: 'شركة الاختبار',
      currency: 'JOD',
      endpoint: '192.168.1.10',
      port: '8081',
      deviceName: 'جهاز الاختبار',
      branchRole: BranchDeviceRole.additional,
      selectedBranchId: 7,
      selectedBranchName: 'فرع إربد',
      selectedBranchCode: 'IRB',
      accountUsername: 'branch.admin',
      offlineDays: 5,
    );

Map<String, Object?> _setupDraftJson(SetupDraft s) => {
      'profile': s.profile.name,
      'developerPassword': _mask(s.developerPassword),
      'companyName': s.companyName,
      'companyPhone': s.companyPhone,
      'companyAddress': s.companyAddress,
      'businessType': s.businessType,
      'currency': s.currency,
      'branchName': s.branchName,
      'warehouseName': s.warehouseName,
      'products': s.products,
      'users': s.users,
      'enableTax': s.enableTax,
      'taxRate': s.taxRate,
      'networkMode': s.networkMode.name,
      'serverPortText': s.serverPortText,
      'selectedClientBranchId': s.selectedClientBranchId,
      'syncedBranchesCount': s.syncedBranches.length,
      'companyNameEn': s.companyNameEn,
      'taxNumber': s.taxNumber,
      'commercialRegister': s.commercialRegister,
      'hasLogo': s.logo != null,
      'branchCode': s.branchCode,
      'branchAddress': s.branchAddress,
      'pricesIncludeTax': s.pricesIncludeTax,
      'eInvoiceCountry': s.eInvoiceCountry?.name,
      'cashBoxName': s.cashBoxName,
      'bankSafeName': s.bankSafeName,
      'bankName': s.bankName,
      'bankAccountNumber': s.bankAccountNumber,
      'cliqSafeName': s.cliqSafeName,
      'adminPassword': _mask(s.adminPassword),
      'fiscalYear': s.fiscalYear,
      'hasExtraStage': s.extraStage != null,
    };

Map<String, Object?> _serverInputJson(ServerSetupInput i) => {
      'companyName': i.companyName,
      'companyNameEn': i.companyNameEn,
      'companyPhone': i.companyPhone,
      'companyAddress': i.companyAddress,
      'taxNumber': i.taxNumber,
      'commercialRegister': i.commercialRegister,
      'currency': i.currency,
      'businessProfile': i.businessProfile,
      'businessType': i.businessType,
      'vatEnabled': i.vatEnabled,
      'vatRate': i.vatRate,
      'pricesIncludeTax': i.pricesIncludeTax,
      'eInvoice': i.eInvoice,
      'fiscalYear': i.fiscalYear,
      'branchName': i.branchName,
      'branchCode': i.branchCode,
      'branchAddress': i.branchAddress,
      'warehouseName': i.warehouseName,
      'branches': [
        for (final b in i.branches) {'code': b.code, 'name': b.name},
      ],
      'adminPassword': _mask(i.adminPassword),
      'developerPassword': _mask(i.developerPassword),
      'users': [
        for (final u in i.users)
          {
            'name': u.name,
            'username': u.username,
            'password': _mask(u.password),
            'roleId': u.roleId,
            'roleName': u.roleName,
            'scope': u.scope,
            'forcePasswordChange': u.forcePasswordChange,
          },
      ],
      'offlineDays': i.offlineDays,
      'tablesEnabled': i.tablesEnabled,
      'deliveryEnabled': i.deliveryEnabled,
      'tableSection': i.tableSection,
      'tableNames': i.tableNames,
      'serverPort': i.serverPort,
    };

Map<String, Object?> _buildSnapshot() {
  final standalone = _standalone();
  final hq = _hq();
  final branch = _branch();
  return {
    'standalone': {
      'draftJson': standalone.toJson(),
      'setupDraft': _setupDraftJson(toSetupDraft(standalone, _secrets)),
    },
    'hq': {
      'draftJson': hq.toJson(),
      'serverSetupInput': _serverInputJson(buildServerSetupInput(hq, _secrets)),
    },
    'branch': {'draftJson': branch.toJson()},
  };
}

String _encode(Object? o) =>
    '${const JsonEncoder.withIndent('  ').convert(o)}\n';

void main() {
  setUpAll(() => I18nCatalog.setCatalog(const {}));

  test('contract snapshot matches the reference', () {
    final actual = _encode(_buildSnapshot());
    final file = File(_referencePath);

    if (Platform.environment['UPDATE_CONTRACT_SNAPSHOT'] == '1') {
      file.writeAsBytesSync(utf8.encode(actual));
      return;
    }

    expect(file.existsSync(), isTrue,
        reason: 'missing reference; generate it explicitly with '
            'UPDATE_CONTRACT_SNAPSHOT=1');
    final expected = file.readAsStringSync().replaceAll('\r\n', '\n');
    expect(actual, expected,
        reason: 'the wizard contract changed; if intentional, regenerate '
            'with UPDATE_CONTRACT_SNAPSHOT=1 and review the diff');
  });

  test('the snapshot never contains a real password value', () {
    final text = _encode(_buildSnapshot());
    for (final pw in _labels.keys) {
      expect(text.contains(pw), isFalse, reason: pw);
    }
    expect(text.contains('<unexpected-secret-value>'), isFalse);
  });

  test('every path draft is deterministic across builds', () {
    expect(_encode(_buildSnapshot()), _encode(_buildSnapshot()));
  });
}
