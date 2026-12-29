// حارسُ العقد: كلُّ جدولٍ يُسحَب يحمل مُشغِّلَ الختم على PostgreSQL.
//
// ═══ فئةُ العطب — مقيسةٌ 2026-09-02 ═══
//
// `AppDatabase._syncHardenedTables` هي القائمةُ التي يعلّق عليها
// `_ensurePostgresSyncInfrastructure` مُشغِّلَ `fn_bump_row_version` —
// و**هو الوحيدُ** الذي يختم `last_modified_at` عند الإدراج (SQLite بلا
// مُشغِّلِ إدراجٍ أصلاً). ومسارُ السحب يرشّح بـ
// `last_modified_at IS NOT NULL AND last_modified_at > since`.
//
// فجدولٌ في `pullTables` وغائبٌ عن هذه القائمة يعمل **مرّةً واحدةً**: أوّلُ
// سحبٍ (‏`since = null`) يفرّغه كاملاً، وكلُّ صفٍّ يُدرَج بعده على خادم
// PostgreSQL يُولَد بختمٍ فارغٍ فلا يراه أيُّ عميلٍ أبداً — إلّا أن يُعدَّل.
//
// وهكذا كانت المرحلتان ٢ و٣ (اثنا عشرَ + تسعةَ عشرَ جدولاً) و`purchase_returns`:
// **اثنان وثلاثون جدولاً** في القوائم الستِّ كلِّها وغائبةٌ عن السابعة. ولا
// يمسكه اختبارُ وحدة: `forTesting()` على SQLite، وفحوصُ الهجرة تقيس الأعمدةَ
// لا الختم. فصار لذلك حارسان: هذا يثبّت **العضويّة**، و
// `pg_phase4_sync_columns_pg_test` يثبّت **الختمَ** على PostgreSQL حيّة.
//
// ═══ ما لا يفعله ═══
//
// حارسُ بنيةٍ: عضويّةُ القائمة لا تثبت أنّ المُشغِّلَ رُكِّب فعلاً ولا أنّه
// يختم. ذاك يُقاس على PostgreSQL وحدَها.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';
import 'package:picpos_erp/services/sync/retired_sync_tables.dart';
import 'package:picpos_erp/services/sync/schema_v203_sync_tables.dart';

/// جداولُ في القائمة المصلَّبة وليست في `pullTables` — **بحكمٍ مكتوب**.
///
/// `printers` أُخرجت من السحب بقرار مالك 2026-08-31 (إعدادٌ جهازيّ)، وبقيت
/// هنا لأنّ المُشغِّلَ عليها بلا ضررٍ وأعمدتَها قائمة.
const _hardenedButNotPulled = <String>{
  'printers',
};

void main() {
  final hardened = AppDatabase.syncHardenedTablesForTest.toSet();
  final pulled = DeltaPullService.pullTables.toSet();

  group('مرساةُ الكشف — قبلَ أيِّ حكم', () {
    test('القائمتان مقروءتان وليستا فارغتَين', () {
      expect(hardened.length, greaterThan(40),
          reason: 'القائمةُ المصلَّبةُ انكمشت دون الأربعين الأصليّة');
      expect(pulled.length, greaterThan(40));
    });

    test('ومرساةٌ موجبة: `parties` في الاثنتَين', () {
      expect(hardened, contains('parties'));
      expect(pulled, contains('parties'));
    });

    test('ولا اسمَ مكرَّرٌ في القائمة المصلَّبة', () {
      // مكرَّرٌ يرفع `length` فيجعل فحصَ «المُشغِّلاتُ مركَّبةٌ سلفاً» في
      // `_ensurePostgresSyncInfrastructure` يعدّ أكثرَ ممّا يركّب.
      final list = AppDatabase.syncHardenedTablesForTest;
      expect(list.length, hardened.length,
          reason: 'أسماءٌ مكرَّرة: '
              '${list.where((t) => list.where((u) => u == t).length > 1).toSet()}');
    });
  });

  test('🔴 كلُّ جدولٍ في `pullTables` يحمل مُشغِّلَ PostgreSQL', () {
    final missing = pulled
        .difference(hardened)
        .toList()
      ..sort();

    expect(
      missing,
      isEmpty,
      reason: 'جداولُ تُسحَب وبلا مُشغِّلِ ختمٍ على PostgreSQL:\n'
          '  ${missing.join('\n  ')}\n\n'
          'كلُّ صفٍّ يُدرَج فيها على خادم PostgreSQL يُولَد بـ'
          '`last_modified_at = NULL`، ومسارُ السحب يرشّحه فلا يصل أيَّ '
          'عميلٍ بعد أوّل سحب. أضِف الاسمَ إلى '
          '`AppDatabase._syncHardenedTables`.',
    );
  });

  test('ولا اسمَ بائتٍ في القائمة المصلَّبة', () {
    final ghosts = hardened
        .difference(pulled)
        .difference(_hardenedButNotPulled)
        .toList()
      ..sort();

    expect(ghosts, isEmpty,
        reason: 'أسماءٌ مصلَّبةٌ لا تُسحَب ولا حكمَ لها في '
            '`_hardenedButNotPulled`: ${ghosts.join('، ')} — إمّا حُذف '
            'الجدولُ أو أُعيدت تسميتُه، والقائمةُ تحمي جدولاً لا يُسحَب.');
  });

  test('ومدى الحارس لم ينكمش — المرحلتان ٢ و٣ محميّتان بأسمائهما', () {
    // هذه هي السبعة والعشرون الباقية من الاثنتين والثلاثين التي كُشف غيابُها. حذفُ أحدها من القائمة
    // المصلَّبة يُعيد العطبَ له وحدَه، وفحصُ الفرق أعلاه يمسكه — لكنّ
    // حذفَه من `pullTables` **معاً** يمرّ صامتاً، فيُسمّى هنا.
    const phases2and3 = <String>{
      'asset_categories', 'op_expense_categories', 'bill_of_materials',
      'fixed_assets', 'manufacturing_orders', 'bom_components',
      'op_expenses', 'asset_depreciations', 'mfg_order_costs',
      'landed_cost_sheets', 'landed_cost_items', 'landed_cost_allocations',
      'purchase_returns',
      'employees',
      'table_sections', 'restaurant_tables', 'table_orders',
      'table_order_items', 'table_order_payments',
      'kitchen_stations', 'category_station_mappings',
      'work_orders', 'work_order_items',
      'sales_routes', 'route_visits', 'sales_rep_targets',
      'sales_rep_collections',
    };
    // 32 − الخمسة المتقاعدة (v201 §7-أ) = 27؛ والخمسة يثبّتها الاختبار التالي.
    expect(phases2and3.length, 27);
    final gone = phases2and3
        .difference(hardened)
        .toList()
      ..sort();
    expect(gone, isEmpty,
        reason: 'خرجت من القائمة المصلَّبة: ${gone.join('، ')}');
  });

  test('🔴 v201 §7-ب: الجداول المتقاعدة الخمسة خارج المصلَّبة وخارج السحب', () {
    expect(kRetiredSyncTables, {
      'booking_resources', 'booking_services', 'bookings', 'booking_reminders',
      'table_reservations',
    });
    expect(kRetiredSyncTables.intersection(hardened), isEmpty,
        reason: 'جدولٌ متقاعد ما زال مصلَّباً: مشغِّل ختم على جدولٍ بلا صنف');
    expect(kRetiredSyncTables.intersection(pulled), isEmpty,
        reason: 'جدولٌ متقاعد ما زال في pullTables: يفشل السحب بـ'
            '"no such table" على مضيف 201 جديد');
  });

  test('🔴 v201 §2-ج §3-د: جداول 201 الثلاثة مصلَّبة ومسحوبة (بلا استثناء)', () {
    const three = {
      'delivery_notes', 'delivery_note_items', 'user_branch_permissions',
    };
    expect(three.difference(hardened), isEmpty);
    expect(three.difference(pulled), isEmpty);
  });

  test('🔴 v203: جداول الكومبو والإتاحة والمحطة والحجز في قوائم المزامنة كلها', () {
    const five = {
      'combo_groups', 'combo_items', 'product_channels', 'product_stations',
      'table_bookings',
    };
    expect(five.difference(hardened), isEmpty, reason: 'الختم');
    expect(five.difference(pulled), isEmpty, reason: 'السحب');
    expect(five.difference(DeltaPullService.deltaOnlyTables), isEmpty,
        reason: 'بذر العلامة يخفي ما سبق الإقلاع');
    expect(five.difference(IdNamespaceService.namespacedTables.toSet()), isEmpty);
    // الحجز وحده بيانات عمل: فيه اسم الضيف وهاتفه.
    expect(DeltaPullService.branchScopedPullTables.intersection(five),
        {'table_bookings'});
    expect(five.where((t) => kPullTableHostSchema[t] != 203), isEmpty,
        reason: 'رئيسي 202 لا يُطلب منه جدول لا يعرفه');
    // الأب قبل ابنه: صف يسبق أباه يسقط بالمفتاح الأجنبي.
    int at(String t) => DeltaPullService.pullTables.indexOf(t);
    expect(at('combo_groups'), greaterThan(at('products')));
    expect(at('combo_items'), greaterThan(at('combo_groups')));
    expect(at('product_stations'), greaterThan(at('kitchen_stations')));
    expect(at('table_bookings'), greaterThan(at('table_orders')));
  });
}