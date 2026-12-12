// SEC-1 (ن-18): «بلا دور = بلا صلاحيات»، وإنشاءُ مستخدمٍ بلا دور مرفوض.
//
// الاختباراتُ التي كانت تنشئ مستخدماً بلا دور (لأنّ الدورَ لا يعنيها) تسند
// له الآن دوراً **فارغاً** صريحاً: لا صلاحيةَ فيه، فسلوكُ المستخدم في
// الاختبار هو نفسُه (لا يملك شيئاً)، والفرقُ أنّ الصفَّ صار مشروعاً.
import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';

const String kEmptyTestRoleName = 'بلا صلاحيات (test)';

/// رقمُ دورٍ بلا أيّ صلاحية (يُنشأ عند أوّل طلب).
Future<int> emptyRoleId(AppDatabase db) async {
  final existing = await (db.select(db.roles)
        ..where((r) => r.name.equals(kEmptyTestRoleName))
        ..limit(1))
      .getSingleOrNull();
  if (existing != null) return existing.id;
  return db.into(db.roles).insert(
        RolesCompanion.insert(name: kEmptyTestRoleName),
      );
}

/// صفٌّ قديمٌ بلا دور: لا يُنشأ اليوم إلا بكتابةٍ مباشرة في القاعدة.
Future<void> stripRoleForLegacyRow(AppDatabase db, int userId) =>
    (db.update(db.users)..where((u) => u.id.equals(userId)))
        .write(const UsersCompanion(roleId: Value(null)));
