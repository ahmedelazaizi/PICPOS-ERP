// SEC-1 (ن-18): «بلا دور = بلا صلاحيات» على واجهة المضيف.
//
// `POST /api/users` كان ينشئ مستخدماً بلا دور، و`PUT /api/users/<id>` كان
// ينزع دورَ أيّ مستخدم (ومنهم مديرُ النظام الأصليّ: حارسُه كان يفحص الدورَ
// غيرَ الفارغ فقط). المستخدمُ بلا دور لا يملك شيئاً، فالطلبُ خطأُ إدخالٍ
// يُرفض بـ400 ورمزٍ ثابت، ولا يُسنَد دورٌ افتراضيّ.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/auth/user_role_required.dart';
import '../../data/database/database.dart';

/// 400 `role_required`.
Response userRoleRequiredResponse(int? roleId) => Response(
      400,
      body: jsonEncode({
        'success': false,
        'error': UserRoleRequiredException(roleId).toString(),
        'code': UserRoleRequiredException.code,
      }),
      headers: const {'content-type': 'application/json'},
    );

/// `null` حين يسمّي [roleId] دوراً قائماً، وإلا جوابُ الرفض.
Future<Response?> requireExistingUserRole(AppDatabase db, int? roleId) async {
  if (roleId != null && roleId != 0 && await db.getRoleById(roleId) != null) {
    return null;
  }
  return userRoleRequiredResponse(roleId);
}
