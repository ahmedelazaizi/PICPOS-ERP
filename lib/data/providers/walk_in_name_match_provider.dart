import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/walk_in_name_match_service.dart';
import 'providers.dart';

export '../../services/walk_in_name_match_service.dart'
    show WalkInMatch, WalkInNameMatcher, kWalkInNameMatchPromptKey, walkInSettingOn;

/// مطابقُ «الاسم الحرّ ⇒ عميلٌ مسجَّل» الموصولُ بقاعدة البيانات ونطاقِ فروع
/// المستخدم. تستهلكه شاشاتُ البيع ولا تستورد `data/database`.
final walkInNameMatcherProvider = Provider<WalkInNameMatcher>((ref) {
  return WalkInNameMatcher.forDatabase(
    ref.watch(databaseProvider),
    () async => (await ref.read(branchScopeProvider.future)).allowedBranchIds,
  );
});
