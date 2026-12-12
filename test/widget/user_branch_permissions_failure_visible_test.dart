// بلاغ «منح فردي لا يتحدث ولا رسالة»: أي فشل في الحفظ (رفض، استثناء غير متوقع،
// أو كتابة لا يظهر أثرها) يجب أن يظهر في حوار لا يزول وحده، لا toast عابر ولا
// صمتاً. مزوّدات مُبدَّلة بمستودع وهمي.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/user_branch_permissions.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart';

import '../helpers/fake_user_branch_permissions_repo.dart';

/// يقبل الكتابة بلا أن يحفظ شيئاً: يحاكي حفظاً لا يظهر أثره في القراءة.
class _NoEffectRepo extends FakeUbpRepo {
  _NoEffectRepo() : super(grants: const [], access: const [UserBranchAccessEntry(branchId: 11)]);

  @override
  Future<void> setGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  }) async {}
}

FakeUbpRepo _repo() => FakeUbpRepo(
    grants: const [], access: const [UserBranchAccessEntry(branchId: 11)]);

Future<void> _pump(WidgetTester t, FakeUbpRepo repo) async {
  t.view.physicalSize = const Size(1366, 800);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      userBranchPermissionsRepositoryProvider.overrideWithValue(repo),
      ubpBranchOptionsProvider
          .overrideWith((ref) async => const [BranchOption(11, 'الفرع الرئيسي')]),
      ubpRoleOptionsProvider.overrideWith((ref) async => const []),
      canManageUserPermissionsProvider.overrideWithValue(true),
      userBranchGrantsDisabledReasonProvider.overrideWithValue(null),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('ar'),
      builder: (c, w) =>
          Directionality(textDirection: TextDirection.rtl, child: w!),
      home: const UserBranchPermissionsScreen(userId: 7, userName: 'mahmoud'),
    ),
  ));
  await t.pumpAndSettle();
  await t.enterText(find.byKey(const Key('ubp-search')), 'stock_view');
  await t.pumpAndSettle();
}

Future<void> _grant(WidgetTester t) async {
  await t.tap(find.byKey(const Key('ubp-toggle-stock_view-allow')));
  await t.pumpAndSettle();
  await t.enterText(find.byKey(const Key('ubp-reason-field')), 'موظف مخزني جديد');
  await t.pump();
  await t.tap(find.text('تأكيد'));
  await t.pumpAndSettle(const Duration(seconds: 30));
}

void main() {
  testWidgets('رفض الخادم يظهر في حوار يبقى بعد زوال أي toast', (t) async {
    final repo = _repo()
      ..writeError = const UserPermissionsFailure('كود الصلاحية غير معرَّف: stock_view',
          code: 'unknown_permission_code', status: 422);
    await _pump(t, repo);
    await _grant(t);
    expect(find.byKey(const Key('ubp-error-dialog')), findsOneWidget);
    expect(find.textContaining('كود الصلاحية غير معرَّف'), findsOneWidget);
    await t.tap(find.byKey(const Key('ubp-error-dialog-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ubp-error-dialog')), findsNothing);
  });

  testWidgets('استثناء غير UserPermissionsFailure لا يضيع صامتاً', (t) async {
    final repo = _repo()..writeError = StateError('boom-sqlite');
    await _pump(t, repo);
    await _grant(t);
    expect(find.byKey(const Key('ubp-error-dialog')), findsOneWidget);
    expect(find.textContaining('خطأ غير متوقع أثناء الحفظ'), findsOneWidget);
    expect(find.textContaining('boom-sqlite'), findsOneWidget);
  });

  testWidgets('كتابة بلا أثر في القراءة تُبلَّغ ولا تُعلَن نجاحاً', (t) async {
    await _pump(t, _NoEffectRepo());
    await _grant(t);
    expect(find.byKey(const Key('ubp-error-dialog')), findsOneWidget);
    expect(find.textContaining('لم يظهر أثر التغيير'), findsOneWidget);
    expect(find.text('تم حفظ التغيير'), findsNothing);
  });

  testWidgets('النجاح: يتحدث الصف فوراً ويظهر toast النجاح بلا حوار خطأ',
      (t) async {
    final repo = _repo();
    await _pump(t, repo);
    await _grant(t);
    expect(find.byKey(const Key('ubp-error-dialog')), findsNothing);
    expect(find.text('تم حفظ التغيير'), findsOneWidget);
    final badge = find.descendant(
        of: find.byKey(const Key('ubp-state-stock_view')),
        matching: find.byType(Text));
    expect(t.widgetList<Text>(badge).first.data, 'مسموح فردياً');
  });
}
