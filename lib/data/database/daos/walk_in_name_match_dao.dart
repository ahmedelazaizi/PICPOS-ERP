// مرشّحو مطابقة «الاسم/الهاتف الحرّ» لعميلٍ مسجَّل (الدفعة ب2 من ربط النقدي).
// مكتبةٌ مستقلّة (امتدادٌ على AppDatabase) — تُستعمل عبر
// `services/walk_in_name_match_service.dart` لا من الشاشات.
import 'package:drift/drift.dart';

import '../../../core/utils/arabic_utils.dart';
import '../../../core/utils/phone_normalizer.dart';
import '../database.dart';

/// مرشَّحٌ من جدول الأطراف (ما يلزم للمطابقة وللعرض فقط).
typedef WalkInCandidate = ({int id, String name, String? phone});

/// نفسُ تطبيع [ArabicUtils.normalize] على العمود داخل SQL: التشكيل
/// (U+064B–U+0652) وأ/إ/آ ⇒ ا، وة ⇒ ه، وى ⇒ ي. هو **تضييقٌ** فقط؛ والحكمُ
/// النهائيُّ دائماً بـ[ArabicUtils.normalize] نفسِها في Dart.
String _normalizedNameSql(String col) {
  var e = "COALESCE($col, '')";
  for (var c = 0x064B; c <= 0x0652; c++) {
    e = "REPLACE($e, '${String.fromCharCode(c)}', '')";
  }
  for (final a in const ['أ', 'إ', 'آ']) {
    e = "REPLACE($e, '$a', 'ا')";
  }
  e = "REPLACE($e, 'ة', 'ه')";
  e = "REPLACE($e, 'ى', 'ي')";
  return 'TRIM($e)';
}

extension WalkInNameMatchDao on AppDatabase {
  /// عملاءُ مسجَّلون (نشطون، غيرُ محذوفين، **غيرُ النظاميّين وشركاتِ التوصيل**، ضمن
  /// [allowedBranchIds]، `null` = كلُّ الفروع) قد يطابقون [name] أو [phone].
  ///
  /// استعلامٌ **واحد** وخفيف، بحدٍّ أقصى 20 صفاً. الهاتفُ يُضيَّق بآخر 4 خاناتٍ
  /// (كالمنتقي) فيفوت المخزَّنُ بتنسيقٍ متقطّعٍ جداً — وفواتُه يعني «لا
  /// حوار» وهو الجانبُ الآمن. الحكمُ بالتطابق التامّ في طبقة الخدمة.
  Future<List<WalkInCandidate>> findWalkInMatchCandidates({
    String? name,
    String? phone,
    Set<int>? allowedBranchIds,
  }) async {
    if (allowedBranchIds != null && allowedBranchIds.isEmpty) return const [];
    final vars = <Variable>[];
    final or = <String>[];
    final n = ArabicUtils.normalize(name ?? '');
    if (n.isNotEmpty) {
      or.add('${_normalizedNameSql('name')} = ?');
      vars.add(Variable.withString(n));
    }
    final digits = normalizePhone(phone);
    if (digits.isNotEmpty) {
      or.add("COALESCE(phone, '') LIKE ?");
      vars.add(Variable.withString('%${digits.substring(digits.length - 4)}%'));
    }
    if (or.isEmpty) return const [];
    final where = StringBuffer(
      'is_active = ${sqlBool(true)} AND is_customer = ${sqlBool(true)} '
      'AND is_delivery_company = ${sqlBool(false)} '
      'AND deleted_at IS NULL AND system_role IS NULL AND (${or.join(' OR ')})',
    );
    if (allowedBranchIds != null) {
      final ids = allowedBranchIds.toList();
      final scope = ids
          .map((_) => "(',' || COALESCE(branch_ids, '') || ',') LIKE ?")
          .join(' OR ');
      where.write(' AND (is_global = ${sqlBool(true)} OR $scope)');
      vars.addAll([for (final id in ids) Variable.withString('%,$id,%')]);
    }
    final rows = await customSelect(
      'SELECT id, name, phone FROM parties WHERE $where ORDER BY id LIMIT 20',
      variables: vars,
      readsFrom: {parties},
    ).get();
    return [
      for (final r in rows)
        (
          id: (r.data['id'] as num).toInt(),
          name: (r.data['name'] as String?) ?? '',
          phone: r.data['phone'] as String?,
        ),
    ];
  }
}
