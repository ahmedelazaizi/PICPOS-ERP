// ASM-1 (4): «الدور الافتراضي لا يتأثر بالرفض: كل عمليات الدور اليومية تعمل».
//
// على الشركة الاصطناعية، لكل دورٍ افتراضيّ:
//  (أ) كل رمزٍ يحمله الدور نمطُ منحه الفعليّ `allow` (لا رمز يحتاج موافقة)؛
//  (ب) مجموعة عمليات يومية نموذجية عبر المضيف (HTTP، جلسة المستخدم نفسه، بلا
//      أي إثبات موافقة) تنجح كلها، ولا ردّ `approval_required` واحد.
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/permission_grant_mode.dart';

import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';
import 'synthetic_company.dart';

typedef _Op = (String name, String? code, Future<ApiResp> Function(LanDevice d, SynthUser u));

void main() {
  late SyntheticCompany co;

  setUp(() async => co = await SyntheticCompany.build());
  tearDown(() async => co.close());

  List<_Op> reads() => [
        ('عرض الأصناف', null, (d, _) => d.get('/api/products')),
        ('عرض المبيعات', null, (d, _) => d.get('/api/sales')),
        ('عرض العملاء', null, (d, _) => d.get('/api/parties')),
      ];

  _Op shiftOpen() => ('فتح وردية', PermissionCodes.posShiftOpen,
      (d, u) async {
        await giveTill(co.db, u.id);
        return d.post('/api/shifts/open', {
          'userId': u.id,
          'openingBalance': 100,
          'branchId': co.branch1,
          'globalId': 'asm4-shift-${u.username}',
        });
      });

  _Op sale() => ('فاتورة بيع نقدية', 'sales_create',
      (d, u) => d.post('/api/sales', {
            'invoiceNumber': 'ASM4-${u.username}',
            'globalId': 'asm4-sale-${u.username}',
            'customerId': co.customerIds.first,
            'warehouseId': co.warehouse1,
            'branchId': co.branch1,
            'userId': u.id,
            'subtotal': 20.0,
            'discount': 0.0,
            'tax': 0.0,
            'total': 20.0,
            'paid': 20.0,
            'paymentMethod': 'cash',
            'cashAmount': 20.0,
            'items': [
              {
                'productId': co.productIds.first,
                'quantity': 2.0,
                'unitPrice': 10.0,
                'total': 20.0,
                'costPrice': 6.0,
              },
            ],
          }));

  _Op product() => ('إضافة صنف', PermissionCodes.productsAdd,
      (d, u) => d.post('/api/products', {
            'code': 'ASM4-${u.username}',
            'name': 'صنف-اصطناعي-${u.username}',
            'salePrice': 5.0,
            'costPrice': 3.0,
            'globalId': 'asm4-product-${u.username}',
          }));

  _Op journal() => ('قيد يومية', PermissionCodes.accountingJournal,
      (d, u) async {
        // القيد اليدوي عملية يومية في «الكاملة» فقط (LITE-1: «لايت» ترفضه حتى للمدير)؛
        // بقية العمليات تبقى على الإصدار الافتراضي.
        EffectiveEdition.debugOverride = kEditionFull;
        addTearDown(() => EffectiveEdition.debugOverride = null);
        final accounts = await co.db.select(co.db.accounts).get();
        final leaves = accounts
            .where((a) => !accounts.any((child) => child.parentId == a.id))
            .toList();
        return d.post('/api/journals', {
          'description': 'قيد اصطناعي يومي',
          'globalId': 'asm4-je-${u.username}',
          'lines': [
            {'accountId': leaves[0].id, 'debit': 5, 'credit': 0},
            {'accountId': leaves[1].id, 'debit': 0, 'credit': 5},
          ],
        });
      });

  _Op adjust() => ('تسوية مخزون', PermissionCodes.inventoryEdit,
      (d, u) => d.post('/api/inventory/adjust', {
            'productId': co.productIds.last,
            'warehouseId': co.warehouse1,
            'quantity': 5,
            'type': 'adjustment',
            'notes': 'تسوية اصطناعية',
          }));

  // الأدوار الافتراضية الرئيسية وعملياتها اليومية النموذجية.
  Map<String, List<_Op>> plan() => {
        'كاشير': [...reads(), shiftOpen(), sale()],
        'كاشير متقدم': [...reads(), shiftOpen(), sale()],
        'مدير فرع': [...reads(), shiftOpen(), sale(), product()],
        // لا يحمل «محاسب» ولا «مدير مالي» رمز القيد اليدوي في البذر الحالي (انظر
        // سطر الملاحظة أدناه)، فعملياتهما اليومية هنا قراءات.
        'محاسب': reads(),
        'مدير مالي': reads(),
        'محاسب متقدم': reads(),
        'مدير مخزون': [...reads(), product(), adjust()],
        'مخزني': [...reads(), product(), adjust()],
        'مشرف مخزن': [...reads(), adjust()],
        'موظف مخزن': reads(),
        'مدير النظام': [...reads(), shiftOpen(), sale(), product(), journal(), adjust()],
      };

  test('كل رمز في كل دور افتراضي ممنوح كاملاً (لا يحتاج موافقة)', () async {
    var total = 0;
    var allow = 0;
    for (final role in SyntheticCompany.templateRoles) {
      final u = co.byRole[role]!;
      final codes = (await co.db.getUserPermissionCodes(u.id))
          .where((c) =>
              c != 'system_admin' &&
              !c.startsWith(PermissionCodes.conditionalPrefix))
          .toList();
      var ok = 0;
      final notAllow = <String>[];
      for (final c in codes) {
        final mode = await co.db.userGrantMode(u.id, c);
        if (mode == PermissionCodes.grantAllow) {
          ok++;
        } else {
          notAllow.add('$c=$mode');
        }
      }
      total += codes.length;
      allow += ok;
      asmReport('4|grant_mode|$role|codes=${codes.length}|allow=$ok'
          '|other=${notAllow.length}');
      expect(notAllow, isEmpty, reason: role);
    }
    asmReport('4|grant_mode|summary|roles=${SyntheticCompany.templateRoles.length}'
        '|codes=$total|allow=$allow');
  });

  test('العمليات اليومية لكل دور افتراضي تنجح عبر المضيف بلا موافقة', () async {
    final p = plan();
    expect(p.keys.toSet(), SyntheticCompany.templateRoles);
    var ran = 0;
    var passed = 0;
    var approvalRequired = 0;
    for (final e in p.entries) {
      final u = co.byRole[e.key]!;
      final d = await co.signIn(u);
      final failures = <String>[];
      for (final (name, code, run) in e.value) {
        if (code != null) {
          expect(await co.db.userGrantMode(u.id, code, branchId: co.branch1),
              PermissionCodes.grantAllow,
              reason: '${e.key}: $code');
        }
        final r = await run(d, u);
        ran++;
        if (r.code == 'approval_required') approvalRequired++;
        if (r.status == 200 && r.code != 'approval_required') {
          passed++;
        } else {
          failures.add('$name → $r');
        }
      }
      asmReport('4|ops|${e.key}|ops=${e.value.length}'
          '|ok=${e.value.length - failures.length}'
          '|names=${e.value.map((o) => o.$1).join('، ')}');
      expect(failures, isEmpty, reason: e.key);
    }
    final holders = <String>[];
    for (final role in SyntheticCompany.templateRoles) {
      final codes = await co.db.getUserPermissionCodes(co.byRole[role]!.id);
      if (codes.contains(PermissionCodes.accountingJournal)) holders.add(role);
    }
    asmReport('4|note|accounting_journal_holders=${holders.join('، ')}');
    asmReport('4|ops|summary|roles=${p.length}|ops=$ran|ok=$passed'
        '|approval_required=$approvalRequired');
    expect(approvalRequired, 0);
  });
}
