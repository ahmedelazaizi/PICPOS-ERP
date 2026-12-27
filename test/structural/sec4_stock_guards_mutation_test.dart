// SEC-4 (العيب 324): طفراتٌ على حراسات شاشات المخزون المحلية. لكلّ حراسةٍ:
//  ١) تُوجد في المصدر الحاليّ، ويطابق SHA-256 لنصّها المثبَّتَ أدناه (فأيُّ تعديلٍ
//     صامت لها يُسقط الاختبارَ ويُراجَع عمداً)؛
//  ٢) الطفرةُ المسموحة (تعطيلُ الحراسة في الذاكرة) تُغيّر SHA-256 للملف وتُسقط
//     كاشفَ الحراسة — أي أنّ الكاشف يرى الطفرةَ فعلاً؛
//  ٣) لا يُكتب شيءٌ على القرص: SHA-256 للملف بعد الاختبار يطابق ما قبله.
// الاختباراتُ السلوكيّةُ لكلّ حراسةٍ في `sec4_*_guard_test.dart` وتحت `test/unit`.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

class _Guard {
  const _Guard(this.name, this.path, this.pattern, this.disabled, this.pinnedSha);

  final String name;
  final String path;

  /// كاشفُ الحراسة (على نصٍّ بنهايات LF).
  final String pattern;

  /// ما يحلّ محلّ نصّ الحراسة في الطفرة (الحراسةُ معطَّلة).
  final String disabled;

  /// SHA-256 لنصّ الحراسة المطابَق.
  final String pinnedSha;
}

String _lf(String s) => s.replaceAll('\r\n', '\n');
String _sha(String s) => sha256.convert(utf8.encode(s)).toString();

const _screen = 'lib/presentation/inventory_picpos/screens/inventory_picpos_screen.dart';
const _movTab = 'lib/presentation/inventory_picpos/widgets/inventory_movements_tab_picpos.dart';
const _cardScreen = 'lib/presentation/item_card_picpos/screens/item_card_picpos_screen.dart';
const _cardTabs = 'lib/presentation/item_card_picpos/widgets/item_card_tabs.dart';
const _whProviders = 'lib/presentation/warehouses_picpos/providers/warehouse_locations_providers.dart';
const _whCard = 'lib/presentation/warehouses_picpos/screens/warehouse_card_picpos_screen.dart';
const _whTree = 'lib/presentation/warehouses_picpos/widgets/locations_tree_view.dart';
const _reports = 'lib/presentation/reports_picpos/screens/reports_picpos_catalog_sales_inventory.dart';

final _guards = <_Guard>[
  const _Guard('تبويب الأرصدة بـ inventory_view', _screen,
      r'      if \(canBalances\)\n        \(', '      if (true)\n        (', '8e67dd34840dab15db68c70d6a119a980456319efc1c22fe4aef4b552058dbcc'),
  const _Guard('تبويب الحركات بـ stock_view', _screen,
      r'      if \(canMovements\)\n        \(', '      if (true)\n        (', 'dfcd1b316919522c80079079785d58abe3fc2451a058b7da65a817ad7dcf265d'),
  const _Guard('مصدر الصلاحية: الأرصدة', _screen,
      r'final canBalances = ref\.watch\(canViewStockBalancesProvider\);',
      'final canBalances = true;', 'fe527a4cd26553e9c57fe8ce96329dc7cba56716dba0f6150ee4bc9c32ba2a89'),
  const _Guard('مصدر الصلاحية: الحركات', _screen,
      r'final canMovements = ref\.watch\(canViewStockMovementsProvider\);',
      'final canMovements = true;', '3880e66302ccfc24e424ed4896d1b0bc0fb1a65b840fc33730a7e1c9eba3cfb9'),
  const _Guard('قصّ مرشّح المستودعات على النطاق', _screen,
      r'if \(StockReadAccess\.inScope\(readable, w\.id\)\) w,', 'w,', 'a8525a6d3712ff3e70c11a9ce95d9d779924b0f1f1ae0fc691bcf255e99c4647'),
  const _Guard('خريطة الأرصدة المقصورة للصفحات', _screen,
      r'await ref\.read\(scopedStockMapProvider\(warehouseId\)\.future\);',
      'await ref.read(warehouseStockMapProvider(warehouseId ?? 0).future);', '0dad42a156c124c62fbd39e7d29cfe005100557196100b23e74a4ef13ed82034'),
  const _Guard('قصّ صفوف الحركات على النطاق', _movTab,
      r'\(m\) => StockReadAccess\.inScope\(\n\s*readable,\n\s*m\.warehouseId,\n\s*\),',
      '(m) => true,', '20c52b86a8874a78e4a17542843fbbc0910a4f1607e1f99ff1f282df258ead09'),
  const _Guard('بطاقة الصنف: تبويب الحركة بـ stock_view', _cardScreen,
      r"if \(canMovements\) \(tr\('الحركة'\), ItemMovementsTab\(productId: p\.id\)\),",
      "(tr('الحركة'), ItemMovementsTab(productId: p.id)),", '0e7f8ea034b4d02c044b1405513396a92620120eddf5015cda24d0ee3e2931f4'),
  const _Guard('بطاقة الصنف: أرصدةٌ مقصورةٌ على النطاق', _cardScreen,
      r'final data = rawData\.scopedTo\(readableAsync\.value\);',
      'final data = rawData;', 'ccce0de93d47d422bce815488fecf1ca7cc1c51943940a6e05cb04342d87f96d'),
  const _Guard('بطاقة الصنف: حركاتٌ مقصورةٌ على النطاق', _cardTabs,
      r'if \(StockReadAccess\.inScope\(readable, m\.warehouseId\)\) m,', 'm,', 'e873fed7e4ecc488538c4cfbb451f21f8cdb076e211eefc0f9d3813adb1bbe55'),
  const _Guard('قائمة المستودعات مقصورةٌ على النطاق', _whProviders,
      r'if \(StockReadAccess\.inScope\(readable, w\.id\)\) w,', 'w,', 'a8525a6d3712ff3e70c11a9ce95d9d779924b0f1f1ae0fc691bcf255e99c4647'),
  const _Guard('مستودعٌ بالمعرّف خارج النطاق ⇒ لا شيء', _whProviders,
      r'if \(!StockReadAccess\.inScope\(readable, id\)\) return null;', '', 'd4e5a26db4c88f8fd68c25e8752d95d40da3c0219647430ee026ccecc4b90bd3'),
  const _Guard('بطاقة المستودع: قيمةُ المخزون بـ inventory_view', _whCard,
      r'final showStock = ref\.watch\(canViewStockBalancesProvider\);',
      'final showStock = true;', '9da59c556415e102800d04840d344fa4f9025c820d6d77868e361c3f3ddd821e'),
  const _Guard('شجرة المواقع: الأرصدةُ بـ inventory_view', _whTree,
      r'final showQty = ref\.watch\(canViewStockBalancesProvider\);',
      'final showQty = true;', 'd53389c8cb0d58dd06329a1efe042927aa03d42bf3e6d5e0303389d82544a6e8'),
  const _Guard('تقرير «حركة الأصناف» بـ stock_view', _reports,
      r"كرت صنف تفصيلي مع كل العمليات'\),\n\s*//[^\n]*\n\s*permission: PermissionCodes\.stockView,",
      "كرت صنف تفصيلي مع كل العمليات'),", '17b4ff3ec1fe760729bbaad582e03924caccce6f36fa66775a43b8233ef3775f'),
  const _Guard('تقرير «التحويلات بين الفروع» بـ stock_view', _reports,
      r"سجل التحويلات وحركة المخزون'\),\n\s*//[^\n]*\n\s*permission: PermissionCodes\.stockView,",
      "سجل التحويلات وحركة المخزون'),", 'ed6c628dcb5733bef3b9dc83c666243111b644f3091fb8615221ebacc01f1621'),
  const _Guard('تقرير «المخزون الحالي» بـ inventory_view', _reports,
      r"أرصدة وقيم المخزون بالتكلفة والبيع'\),\n\s*//[^\n]*\n\s*permission: PermissionCodes\.inventoryView,",
      "أرصدة وقيم المخزون بالتكلفة والبيع'),", '5a1ca0bcb2bd8ff76583fc89dc5ca23a8fed7fe8bffadca107dc553971e7bdd0'),
];

void main() {
  final before = <String, String>{};

  setUpAll(() {
    for (final g in _guards) {
      before[g.path] = _sha(File(g.path).readAsStringSync());
    }
  });

  for (final g in _guards) {
    test('حراسة: ${g.name}', () {
      final src = _lf(File(g.path).readAsStringSync());
      final re = RegExp(g.pattern);
      final m = re.firstMatch(src);
      expect(m, isNotNull, reason: 'الحراسة غير موجودة في ${g.path}');
      expect(_sha(m!.group(0)!), g.pinnedSha,
          reason: 'نصُّ الحراسة تغيّر (${g.name}): ${_sha(m.group(0)!)}');

      // الطفرة: تعطيلُ الحراسة في الذاكرة.
      final mutated = src.replaceFirst(re, g.disabled);
      expect(_sha(mutated), isNot(_sha(src)));
      expect(re.hasMatch(mutated), isFalse,
          reason: 'الكاشف لم يلحظ الطفرة (${g.name})');
    });
  }

  test('لا ملفَّ كُتب أثناء الطفرات (SHA-256 للملفات قبلَ == بعد)', () {
    for (final g in _guards) {
      expect(_sha(File(g.path).readAsStringSync()), before[g.path],
          reason: g.path);
    }
  });
}
