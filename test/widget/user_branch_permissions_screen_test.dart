// P3-ب2: شاشة «الفروع والصلاحيات» (الصلاحيات الفردية لكل مستخدم ولكل فرع)
// ومبدّل فرع الصلاحيات. مزوّدات مُبدَّلة بمستودع وهمي. ومع P3B2_SNAPSHOTS=1
// تُكتب اللقطات إلى D:\qa\screens\p3b2\.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/user_branch_permissions.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/user_branch_permissions_entry.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/widgets/permission_branch_switcher.dart';

import '../helpers/fake_user_branch_permissions_repo.dart';
import '../helpers/screenshot_fonts.dart';

final _snap = Platform.environment['P3B2_SNAPSHOTS'] == '1';
const _outDir = r'D:\qa\screens\p3b2';
final _boundary = GlobalKey();

const _branches = [
  BranchOption(11, 'الفرع الرئيسي'),
  BranchOption(12, 'فرع الإسكندرية'),
  BranchOption(13, 'فرع طنطا'),
];
const _roles = [RoleOption(2, 'كاشير'), RoleOption(3, 'محاسب')];

UserBranchGrant _g(int id, int branch, String code, String effect,
        {String? reason}) =>
    UserBranchGrant(
        id: id, branchId: branch, code: code, effect: effect, reason: reason);

EffectiveEntry _e(String code, EffectiveSource s, {bool granted = true}) =>
    EffectiveEntry(code: code, granted: granted, source: s);

/// مستخدم بثلاثة فروع ومنح مختلطة.
FakeUbpRepo _mixedRepo() => FakeUbpRepo(
      grants: [
        _g(1, 11, PermissionCodes.posAccess, 'deny', reason: 'إيقاف مؤقت'),
        _g(2, 11, 'sales_delete', 'allow', reason: 'مشرف الوردية'),
        _g(3, 12, PermissionCodes.posDiscount, 'allow'),
        _g(4, 11, PermissionCodes.posReturn, 'allow'),
        _g(5, 0, PermissionCodes.posReturn, 'deny', reason: 'قرار الإدارة'),
      ],
      access: const [
        UserBranchAccessEntry(branchId: 11),
        UserBranchAccessEntry(branchId: 12, roleId: 3),
        UserBranchAccessEntry(branchId: 13),
      ],
      reports: {
        11: [
          _e(PermissionCodes.posAccess, EffectiveSource.individualDeny,
              granted: false),
          _e('sales_delete', EffectiveSource.individualAllow),
          _e(PermissionCodes.posDiscount, EffectiveSource.userGroup),
          _e(PermissionCodes.posReturn, EffectiveSource.individualDeny,
              granted: false),
          _e('sales_view', EffectiveSource.userGroup),
        ],
        12: [
          _e(PermissionCodes.posAccess, EffectiveSource.branchGroup),
          _e(PermissionCodes.posDiscount, EffectiveSource.individualAllow),
          _e('sales_view', EffectiveSource.branchGroup),
        ],
      },
    );

Future<void> _pump(
  WidgetTester tester,
  FakeUbpRepo repo, {
  bool canManage = true,
  String? disabled,
  List<BranchOption> branches = _branches,
  double width = 1366,
  double height = 800,
  Widget? home,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      userBranchPermissionsRepositoryProvider.overrideWithValue(repo),
      ubpBranchOptionsProvider.overrideWith((ref) async => branches),
      ubpRoleOptionsProvider.overrideWith((ref) async => _roles),
      canManageUserPermissionsProvider.overrideWithValue(canManage),
      userBranchGrantsDisabledReasonProvider.overrideWithValue(disabled),
    ],
    child: RepaintBoundary(
      key: _boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        builder: (c, w) =>
            Directionality(textDirection: TextDirection.rtl, child: w!),
        home: home ??
            const UserBranchPermissionsScreen(userId: 7, userName: 'أحمد علي'),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (!_snap) return;
  final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(_boundary));
  await tester.runAsync(() async {
    final img = await b.toImage(pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_outDir\\$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _search(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const Key('ubp-search')), q);
  await tester.pumpAndSettle();
}

String _stateOf(WidgetTester tester, String code) {
  final badge = find.byKey(Key('ubp-state-$code'));
  expect(badge, findsOneWidget, reason: 'سطر $code غير ظاهر');
  return tester
      .widgetList<Text>(
          find.descendant(of: badge, matching: find.byType(Text)))
      .first
      .data!;
}

void main() {
  setUpAll(loadScreenshotFonts);

  testWidgets('001 الأقسام: تبويبات الفروع الثلاثة + كل الفروع + المجموعة والأزرار',
      (tester) async {
    await _pump(tester, _mixedRepo());
    for (final id in [11, 12, 13, 0]) {
      expect(find.byKey(Key('ubp-branch-$id')), findsOneWidget);
    }
    expect(find.byKey(const Key('ubp-role-dropdown')), findsOneWidget);
    expect(find.byKey(const Key('ubp-effective-btn')), findsOneWidget);
    expect(find.byKey(const Key('ubp-copy-btn')), findsOneWidget);
    expect(find.byKey(const Key('ubp-search')), findsOneWidget);
    expect(find.byKey(const Key('ubp-cat-all')), findsOneWidget);
    // المعدَّلة فردياً أولاً: ظاهرة بلا بحث.
    expect(find.byKey(Key('ubp-row-${PermissionCodes.posAccess}')),
        findsOneWidget);
    expect(find.byKey(const Key('ubp-row-sales_delete')), findsOneWidget);
    await _shot(tester, '01_main_3branches_1366');
    await tester.tap(find.byKey(const Key('ubp-branch-12')));
    await tester.pumpAndSettle();
    await _shot(tester, '11_branch2_group_override_1366');
  });

  testWidgets('002 حالة الكود: من المجموعة / مسموح فردياً / ممنوع فردياً',
      (tester) async {
    await _pump(tester, _mixedRepo());
    await _search(tester, PermissionCodes.posAccess);
    expect(_stateOf(tester, PermissionCodes.posAccess), 'ممنوع فردياً');
    await _search(tester, 'sales_delete');
    expect(_stateOf(tester, 'sales_delete'), 'مسموح فردياً');
    await _search(tester, PermissionCodes.posDiscount);
    expect(_stateOf(tester, PermissionCodes.posDiscount), 'من المجموعة');
    await _search(tester, 'sales_view');
    expect(_stateOf(tester, 'sales_view'), 'من المجموعة');
  });

  testWidgets('003 المنع يغلب المنح بشارة واضحة (allow فرع + deny كل الفروع)',
      (tester) async {
    await _pump(tester, _mixedRepo());
    await _search(tester, PermissionCodes.posReturn);
    expect(_stateOf(tester, PermissionCodes.posReturn), 'ممنوع فردياً');
    expect(find.byKey(Key('ubp-deny-wins-${PermissionCodes.posReturn}')),
        findsOneWidget);
    expect(find.text('المنع يغلب المنح'), findsOneWidget);
    await _shot(tester, '02_deny_wins_badge_1366');
  });

  testWidgets('004 التبديل الثلاثي: السبب إلزامي (الزر معطَّل حتى يُكتب) ثم يُحفظ',
      (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo);
    await _search(tester, 'sales_delete');
    await tester.tap(find.byKey(const Key('ubp-toggle-sales_delete-deny')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ubp-reason-field')), findsOneWidget);
    await _shot(tester, '03_reason_dialog_1366');
    // السبب فارغ: «تأكيد» معطَّل ولا استدعاء.
    final confirm = find.widgetWithText(ElevatedButton, 'تأكيد');
    expect(confirm, findsOneWidget);
    expect(tester.widget<ElevatedButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('ubp-reason-field')), '   ');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(confirm).onPressed, isNull,
        reason: 'مسافات فقط ليست سبباً');
    expect(repo.calls, isEmpty);
    await tester.enterText(find.byKey(const Key('ubp-reason-field')), 'نقل الوردية');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.calls, ['set:11:sales_delete:deny:نقل الوردية']);
    expect(find.text('تم حفظ التغيير'), findsOneWidget);
    expect(_stateOf(tester, 'sales_delete'), 'ممنوع فردياً');
  });

  testWidgets('005 «المجموعة» يلغي المنحة الفردية (revoke) بسبب', (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo);
    await _search(tester, 'sales_delete');
    await tester.tap(find.byKey(const Key('ubp-toggle-sales_delete-group')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ubp-reason-field')), 'انتهت المهمة');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'تأكيد'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['revoke:11:sales_delete:allow:انتهت المهمة']);
  });

  testWidgets('006 إلغاء حوار السبب لا يكتب شيئاً', (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo);
    await _search(tester, 'sales_delete');
    await tester.tap(find.byKey(const Key('ubp-toggle-sales_delete-deny')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);
    expect(_stateOf(tester, 'sales_delete'), 'مسموح فردياً');
  });

  testWidgets('007 رفض الخادم يظهر برسالته ولا يتغير السطر', (tester) async {
    final repo = _mixedRepo()
      ..writeError = const UserPermissionsFailure(
          'لا يمنح أحدٌ صلاحية لا يملكها: sales_delete',
          code: 'not_held_by_actor',
          status: 403);
    await _pump(tester, repo);
    await _search(tester, 'sales_delete');
    await tester.tap(find.byKey(const Key('ubp-toggle-sales_delete-deny')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ubp-reason-field')), 'x');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'تأكيد'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يمنح أحدٌ صلاحية لا يملكها'), findsOneWidget);
    expect(_stateOf(tester, 'sales_delete'), 'مسموح فردياً');
  });

  testWidgets('008 مجموعة الفرع: القائمة تُحفظ بسبب (الفراغ = المجموعة العامة)',
      (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('ubp-role-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('محاسب').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ubp-reason-field')), 'ترقية');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'تأكيد'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['role:11:3:ترقية']);
    // فرع 12 مجموعته «محاسب»: العودة للعامة = null.
    await tester.tap(find.byKey(const Key('ubp-branch-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ubp-role-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المجموعة العامة').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ubp-reason-field')), 'إعادة');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'تأكيد'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'role:12:null:إعادة');
  });

  testWidgets('009 الصلاحية الفعلية: أسباب الأكواد', (tester) async {
    await _pump(tester, _mixedRepo());
    await tester.tap(find.byKey(const Key('ubp-effective-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('ubp-eff-${PermissionCodes.posAccess}')), findsOneWidget);
    expect(find.text('محجوب بمنع فردي (deny)'), findsWidgets);
    expect(find.text('مسموح فردياً (allow)'), findsOneWidget);
    expect(find.text('من المجموعة العامة'), findsWidgets);
    await _shot(tester, '04_effective_permissions_1366');
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
    // فرع 12 له مجموعة فرع.
    await tester.tap(find.byKey(const Key('ubp-branch-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ubp-effective-btn')));
    await tester.pumpAndSettle();
    expect(find.text('من مجموعة الفرع'), findsWidgets);
  });

  testWidgets('010 نسخ صلاحيات فرع إلى فرع + تقرير ما نُسخ', (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('ubp-copy-btn')));
    await tester.pumpAndSettle();
    // زر «نسخ» معطَّل قبل اختيار الهدف والسبب.
    final run = find.widgetWithText(ElevatedButton, 'نسخ');
    expect(tester.widget<ElevatedButton>(run).onPressed, isNull);
    await tester.tap(find.byKey(const Key('ubp-copy-target')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فرع طنطا').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ubp-copy-reason')), 'فرع جديد');
    await tester.pump();
    await tester.tap(run);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ubp-copy-report')), findsOneWidget);
    expect(repo.calls, [
      'set:13:${PermissionCodes.posAccess}:deny:فرع جديد',
      'set:13:sales_delete:allow:فرع جديد',
      'set:13:${PermissionCodes.posReturn}:allow:فرع جديد',
    ]);
    expect(find.textContaining('تم نسخ 3'), findsOneWidget);
  });

  testWidgets('011 البحث والتصفية بالفئة وحالة «لا نتائج»', (tester) async {
    await _pump(tester, _mixedRepo());
    final all = find.byType(ListView).evaluate().length;
    expect(all, greaterThan(0));
    await _search(tester, 'zzz_none');
    expect(find.text('لا صلاحيات مطابقة'), findsOneWidget);
    await _search(tester, '');
    await tester.tap(find.byKey(const Key('ubp-cat-pos')));
    await tester.pumpAndSettle();
    await _search(tester, PermissionCodes.posAccess);
    expect(find.byKey(Key('ubp-row-${PermissionCodes.posAccess}')),
        findsOneWidget);
    expect(find.byKey(const Key('ubp-row-user_permissions_manage')), findsNothing,
        reason: 'فئة البيع السريع لا تعرض كود إدارة الصلاحيات');
  });

  testWidgets('012 كل الفروع: صفوف 0 وحدها وتبديلها بفرع 0', (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('ubp-branch-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ubp-role-dropdown')), findsNothing,
        reason: 'لا مجموعة لـ«كل الفروع»');
    await _search(tester, PermissionCodes.posReturn);
    expect(_stateOf(tester, PermissionCodes.posReturn), 'ممنوع فردياً');
    await _search(tester, 'sales_delete');
    expect(_stateOf(tester, 'sales_delete'), 'غير ممنوح');
    await tester.tap(find.byKey(const Key('ubp-toggle-sales_delete-allow')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ubp-reason-field')), 'عام');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'تأكيد'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['set:0:sales_delete:allow:عام']);
  });

  testWidgets('013 لا فروع للمستخدم: حالة فراغ', (tester) async {
    await _pump(tester, FakeUbpRepo(grants: const [], access: const []));
    expect(find.byKey(const Key('ubp-no-branches')), findsOneWidget);
    expect(find.text('لا فروع لهذا المستخدم'), findsOneWidget);
    await _shot(tester, '05_empty_no_branches_1366');
  });

  testWidgets('014 فرع محذوف: تسمية ورسالة بلا قائمة', (tester) async {
    final repo = FakeUbpRepo(
      grants: const [],
      access: const [
        UserBranchAccessEntry(branchId: 99),
        UserBranchAccessEntry(branchId: 11),
      ],
    );
    await _pump(tester, repo);
    expect(find.text('#99 (محذوف)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ubp-branch-99')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ubp-deleted-branch')), findsOneWidget);
    expect(find.byKey(const Key('ubp-code-list')), findsNothing);
    expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('ubp-effective-btn')))
            .onPressed,
        isNull);
  });

  testWidgets('015 خطأ الشبكة: رسالة + إعادة محاولة تنجح', (tester) async {
    final repo = _mixedRepo()
      ..loadError = const UserPermissionsFailure(
          'تعذّر الاتصال بالخادم، تحقّق من الشبكة وأعد المحاولة',
          code: 'network');
    await _pump(tester, repo);
    expect(find.byKey(const Key('ubp-error')), findsOneWidget);
    expect(find.textContaining('تعذّر الاتصال بالخادم'), findsOneWidget);
    expect(find.textContaining('تحقّق من اتصال الشبكة'), findsOneWidget);
    await _shot(tester, '06_network_error_1366');
    repo.loadError = null;
    await tester.tap(find.byKey(const Key('ubp-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ubp-error')), findsNothing);
    expect(find.byKey(const Key('ubp-branch-11')), findsOneWidget);
  });

  testWidgets('016 خطأ غير الشبكة: رسالة عامة', (tester) async {
    final repo = _mixedRepo()..loadError = StateError('boom');
    await _pump(tester, repo);
    expect(find.text('تعذّر تحميل صلاحيات المستخدم'), findsOneWidget);
  });

  testWidgets('017 التحميل: مؤشر ثم المحتوى', (tester) async {
    final gate = Completer<void>();
    final repo = _SlowRepo(_mixedRepo(), gate.future);
    tester.view.physicalSize = const Size(1366, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userBranchPermissionsRepositoryProvider.overrideWithValue(repo),
        ubpBranchOptionsProvider.overrideWith((ref) async => _branches),
        ubpRoleOptionsProvider.overrideWith((ref) async => _roles),
        canManageUserPermissionsProvider.overrideWithValue(true),
        userBranchGrantsDisabledReasonProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const UserBranchPermissionsScreen(userId: 7, userName: 'أحمد'),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('ubp-loading')), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ubp-loading')), findsNothing);
    expect(find.byKey(const Key('ubp-branch-11')), findsOneWidget);
  });

  testWidgets('018 خادم أقدم من 201: رسالة الترقية بلا قائمة ولا تحميل',
      (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo, disabled: 'تتطلب ترقية الخادم إلى 201');
    expect(find.byKey(const Key('ubp-host-too-old')), findsOneWidget);
    expect(find.text('تتطلب ترقية الخادم إلى 201'), findsOneWidget);
    expect(find.byKey(const Key('ubp-code-list')), findsNothing);
    expect(repo.loads, 0, reason: 'لا استدعاء للمضيف الأقدم');
    await _shot(tester, '07_host_older_than_201_1366');
  });

  testWidgets('019 بلا user_permissions_manage: الشاشة محجوبة وبلا أزرار',
      (tester) async {
    final repo = _mixedRepo();
    await _pump(tester, repo, canManage: false);
    expect(find.byKey(const Key('ubp-denied')), findsOneWidget);
    expect(find.byKey(const Key('ubp-code-list')), findsNothing);
    expect(find.byKey(const Key('ubp-copy-btn')), findsNothing);
    expect(repo.loads, 0);
  });

  for (final manage in [true, false]) {
    testWidgets('020 بند قائمة المستخدم «الفروع والصلاحيات» ${manage ? "يظهر" : "يُخفى"}',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [canManageUserPermissionsProvider.overrideWithValue(manage)],
        child: MaterialApp(
          home: Consumer(builder: (c, ref, _) {
            final item = userBranchPermissionsMenuItem(ref);
            return Scaffold(
                body: PopupMenuButton<String>(
              key: const Key('m'),
              itemBuilder: (_) => [?item],
              child: const Text('menu'),
            ));
          }),
        ),
      ));
      await tester.tap(find.byKey(const Key('m')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('user-branch-permissions-item')),
          manage ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('021 عرض أكبر (1920): الشاشة تتسع بلا فيض', (tester) async {
    await _pump(tester, _mixedRepo(), width: 1920, height: 1000);
    expect(tester.takeException(), isNull);
    await _shot(tester, '08_main_3branches_1920');
  });

  testWidgets('022 عرض 1366 ضيّق: لا استثناء فيض', (tester) async {
    await _pump(tester, _mixedRepo(), width: 1366, height: 700);
    await _search(tester, PermissionCodes.posReturn);
    expect(tester.takeException(), isNull);
  });

  group('مبدّل فرع الصلاحيات', () {
    Future<_FakeOverride> pumpSwitcher(
        WidgetTester tester, List<BranchOption> choices,
        {double width = 1366}) async {
      tester.view.physicalSize = Size(width, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final spy = _FakeOverride();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          permissionBranchChoicesProvider.overrideWith((ref) async => choices),
          permissionBranchIdProvider.overrideWith((ref) async => 11),
          permissionBranchOverrideProvider.overrideWith(() => spy),
        ],
        child: RepaintBoundary(
          key: _boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            builder: (c, w) =>
                Directionality(textDirection: TextDirection.rtl, child: w!),
            home: const Scaffold(
              body: Column(children: [
                PermissionBranchSwitcher(),
                Expanded(child: SizedBox.shrink()),
              ]),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return spy;
    }

    testWidgets('023 لمن له أكثر من فرع: يظهر باسم الفرع الحالي وتبديله',
        (tester) async {
      final spy = await pumpSwitcher(tester, _branches);
      expect(find.byKey(const Key('permissionBranchSwitcher')), findsOneWidget);
      expect(find.text('الفرع الرئيسي'), findsOneWidget);
      await _shot(tester, '09_branch_switcher_1366');
      await tester.tap(find.byKey(const Key('permissionBranchMenu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('فرع طنطا').last);
      await tester.pumpAndSettle();
      expect(spy.selected, [13]);
    });

    testWidgets('024 لمن له فرع واحد أو لا شيء: لا يظهر', (tester) async {
      await pumpSwitcher(tester, const [BranchOption(11, 'الفرع الرئيسي')]);
      expect(find.byKey(const Key('permissionBranchSwitcher')), findsNothing);
      await pumpSwitcher(tester, const []);
      expect(find.byKey(const Key('permissionBranchSwitcher')), findsNothing);
    });

    testWidgets('025 عرض كبير 1920', (tester) async {
      await pumpSwitcher(tester, _branches, width: 1920);
      expect(find.byKey(const Key('permissionBranchSwitcher')), findsOneWidget);
      await _shot(tester, '10_branch_switcher_1920');
    });
  });
}

class _FakeOverride extends PermissionBranchOverrideNotifier {
  final List<int> selected = [];
  @override
  void select(int branchId) => selected.add(branchId);
}

class _SlowRepo extends FakeUbpRepo {
  _SlowRepo(FakeUbpRepo base, this.gate)
      : super(grants: base.grants, access: base.access, reports: base.reports);
  final Future<void> gate;

  @override
  Future<UserBranchPermissionsSnapshot> load(int userId) async {
    await gate;
    return super.load(userId);
  }
}
