// CASH-2 — كلمةُ السر المطلوبة قبل عمليةٍ بعينها: من يمرّرها؟
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/business_profile_provider.dart'
    show adminPasswordServiceProvider;
import '../../core/permissions/permission_codes.dart';
import 'repository_providers.dart' show authRepositoryProvider;

/// كلمةُ المدير المخصّصة ⇒ `0`؛ وكلمةُ/بطاقةُ من يملك [code] **نفسَه** (ومنه
/// مديرُ النظام) ⇒ معرّفُه؛ وغيرُهما ⇒ `null`.
///
/// ⚠️ لا `isSystemRole`: يعني «دورٌ مبنيّ» لا «مدير»، وهو `true` للكاشير
/// والمخزني والمحاسب. والصلاحيةُ المشروطة لا تكفي: صاحبُها يحتاج معتمِداً.
///
/// كلمةُ المدير لا تُسلَّم إلى أجهزة العملاء، فمسارُ المستخدم هو الوحيدُ هناك.
Future<int?> operationApprover(Ref ref, String input, String code) async {
  if (await ref.read(adminPasswordServiceProvider).verify(input)) return 0;
  final auth = ref.read(authRepositoryProvider);
  final found = await auth.authenticateByPasswordOrCard(input.trim());
  if (found == null) return null;
  final codes = await auth.getUserPermissionCodes(found.user.id);
  return codes.contains(code) &&
          !codes.contains(PermissionCodes.conditionalMarker(code))
      ? found.user.id
      : null;
}
