// قراءاتُ منتقي العميل.
// مكتبةٌ مستقلّة (امتدادٌ على AppDatabase) — تُستورَد من مزوّدات
// `data/providers/customer_picker_providers.dart` لا من الشاشات.
import 'package:drift/drift.dart';

import '../../../core/utils/phone_normalizer.dart';
import '../database.dart';

extension CustomerPickerDao on AppDatabase {
  /// بحثٌ بالاسم/الهاتف/الكود في عملاء **نطاق الفرع** (null = كل الفروع).
  ///
  /// الهاتفُ يُطابَق بعد التطبيع (`0101…` = `+20 101…`): لاستعلامٍ رقميٍّ طويل
  /// يُجلَب المرشّحون بآخر 4 خاناتٍ ثم يُرشَّحون في Dart بـ[normalizePhone].
  /// العملاءُ المحذوفون/غيرُ النشطين لا يظهرون (لا اختيارَ لمحذوفٍ).
  Future<List<Party>> searchCustomersForPicker(
    String query, {
    Set<int>? allowedBranchIds,
    int limit = 20,
  }) async {
    if (allowedBranchIds != null && allowedBranchIds.isEmpty) return const [];
    final q = query.trim();
    final vars = <Variable>[];
    final where = StringBuffer(
      'is_active = ${sqlBool(true)} AND is_customer = ${sqlBool(true)} '
      'AND deleted_at IS NULL AND system_role IS NULL',
    );
    if (allowedBranchIds != null) {
      final ids = allowedBranchIds.toList();
      final or = ids
          .map((_) => "(',' || COALESCE(branch_ids, '') || ',') LIKE ?")
          .join(' OR ');
      where.write(' AND (is_global = ${sqlBool(true)} OR $or)');
      vars.addAll([for (final id in ids) Variable.withString('%,$id,%')]);
    }
    final digits = normalizePhone(q);
    final phoneMode = digits.isNotEmpty && RegExp(r'^[\d\s+\-()٠-٩]+$').hasMatch(q);
    if (q.isNotEmpty) {
      if (phoneMode) {
        final tail = digits.substring(digits.length - 4);
        where.write(" AND COALESCE(phone, '') LIKE ?");
        vars.add(Variable.withString('%$tail%'));
      } else {
        where.write(
          " AND (name LIKE ? OR COALESCE(phone, '') LIKE ? OR COALESCE(code, '') LIKE ?)",
        );
        for (var i = 0; i < 3; i++) {
          vars.add(Variable.withString('%$q%'));
        }
      }
    }
    final rows = await customSelect(
      'SELECT * FROM parties WHERE $where ORDER BY name ASC LIMIT ${phoneMode ? 200 : limit}',
      variables: vars,
      readsFrom: {parties},
    ).get();
    var out = rows.map((r) => parties.map(r.data)).toList();
    if (phoneMode) {
      out = out
          .where((p) => normalizePhone(p.phone).endsWith(digits))
          .take(limit)
          .toList();
    }
    return out;
  }

  /// عملاءُ بهذا الهاتف (مطابقةٌ مطبَّعة) داخل نطاق الفرع — لمنع التكرار عند
  /// الإضافة السريعة. أكثرُ من واحدٍ ممكن (هاتفٌ مكرَّر) فيُعرضون كلُّهم.
  Future<List<Party>> findCustomersByPhone(
    String phone, {
    Set<int>? allowedBranchIds,
  }) async {
    final n = normalizePhone(phone);
    if (n.isEmpty) return const [];
    final hits = await searchCustomersForPicker(n,
        allowedBranchIds: allowedBranchIds, limit: 50);
    return hits.where((p) => samePhone(p.phone, phone)).toList();
  }

  /// طرفٌ بمعرّفه (حتى لو محذوفاً) — لبطاقة «عميل محذوف».
  Future<Party?> partyByIdAny(int id) =>
      (select(parties)..where((p) => p.id.equals(id))).getSingleOrNull();
}
