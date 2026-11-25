import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart';

import '../data/database/database.dart';
import 'id_namespace_service.dart';

/// مخطط 201 (عيب الإنتاج «ب» من `p1_gate_failures_analysis`): سحب الحسابات
/// التفاضلي مع الفهرس الفريد الجزئي `ux_accounts_code (code) WHERE deleted_at
/// IS NULL`.
///
/// الحساب الوارد من المضيف بـ`global_id` لا يطابق أي صف محلي، والجهاز بذر
/// دليله محلياً (مثلاً `1111` بمعرّف و`global_id` مختلفين). كان `_upsertRow`
/// ينتهي بـ`INSERT OR REPLACE` بالمعرّف فيصطدم بالفهرس (أو يكرّر الرمز على
/// جهاز بلا الفهرس) فيسقط صف الحساب في دفتر إعادة المحاولة بلا نهاية.
///
/// الإصلاح الأضيق: يُطابَق الحساب القادم بالرمز مع الحساب المحلي **النشط**
/// الذي بهوية مختلفة ويُعدّ التوأم نفسه؛ فيتبنّى هوية الخادم (`global_id`)
/// **ومعرّفه** (فمفاتيح بقية الصفوف المسحوبة تحمل معرّف الخادم) ويُعاد ربط كل
/// مرجع محلي إليه بسلسلة FK الموجودة (`moveLocalRow`)، ثم يكتب السحب العادي
/// فوقه. لا صف مكرر ولا مرجع مكسور.
class DeltaPullAccountTwin {
  const DeltaPullAccountTwin._();

  /// يعيد المعرّف المحلي الذي يجب أن يُطبَّق عليه الصف القادم [row] (وهو
  /// معرّف الخادم بعد المحاذاة)، أو `null` إن لم يوجد توأم بالرمز.
  ///
  /// لا يمسّ `global_id` (يتولاه المنادي بالمسار العام).
  static Future<int?> alignByCode(
      AppDatabase db, Map<String, dynamic> row) async {
    // صف الخادم المحذوف لا يُدمَج: يمرّ بمسار الحذف الناعم العادي.
    if (row['deleted_at'] != null) return null;
    final serverId = row['id'];
    final code = row['code'];
    final gid = row['global_id'];
    if (serverId is! int || code is! String || gid is! String) return null;
    final key = code.trim();
    if (key.isEmpty || gid.isEmpty) return null;

    final twin = await db.customSelect(
      'SELECT id FROM accounts WHERE code = ? AND deleted_at IS NULL '
      'AND (global_id IS NULL OR global_id <> ?) ORDER BY id LIMIT 1',
      variables: [Variable.withString(key), Variable.withString(gid)],
    ).getSingleOrNull();
    final twinId = twin?.read<int?>('id');
    if (twinId == null) return null;
    if (twinId == serverId) return serverId;

    // معرّف الخادم محجوز لحساب محلي آخر بهوية مختلفة: يُزحزَح أولاً.
    final occupant = await db.customSelect(
      'SELECT 1 AS x FROM accounts WHERE id = ? LIMIT 1',
      variables: [Variable.withInt(serverId)],
    ).getSingleOrNull();
    if (occupant != null) {
      await IdNamespaceService.instance
          .renumberLocalRow(db, 'accounts', serverId);
    }
    await IdNamespaceService.instance
        .moveLocalRow(db, 'accounts', twinId, serverId);
    debugPrint('[DeltaPull] accounts code=$key: local twin #$twinId aligned '
        'onto server id #$serverId (references re-pointed)');
    return serverId;
  }
}
