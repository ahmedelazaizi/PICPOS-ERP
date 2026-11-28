// تجهيز اختبارات الاعتماد الذاتي (P5-أ): مستخدمون بأدوار حقيقية.
import 'package:drift/drift.dart';

import '../scenarios/scenario_world.dart';

/// مستخدمٌ بدورٍ غير نظاميٍّ (يُمنح الصلاحيات التي تُطلب عبر [ScenarioWorld.grant]).
Future<int> mkPlainUser(ScenarioWorld w, String name) async {
  final role = await w.db.into(w.db.roles).insert(
      RolesCompanion.insert(name: 'دور $name', isSystemRole: const Value(false)));
  return w.db.createUser(
      username: 'sa_$name', password: 'sa-pass-$name-1', displayName: name, roleId: role);
}

/// مستخدمٌ بدور «مدير النظام» النظاميّ (`isSystemRole && name == 'مدير النظام'`).
Future<int> mkSystemAdmin(ScenarioWorld w, String name) async {
  final role = await (w.db.select(w.db.roles)..where((r) => r.name.equals('مدير النظام')))
      .getSingleOrNull();
  final id = role?.id ??
      await w.db.into(w.db.roles).insert(
          RolesCompanion.insert(name: 'مدير النظام', isSystemRole: const Value(true)));
  return w.db.createUser(
      username: 'sa_$name', password: 'sa-pass-$name-1', displayName: name, roleId: id);
}
