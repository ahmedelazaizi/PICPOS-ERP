// حوارُ إغلاق الوردية (PicPos) — قرار المالك: الفرقُ لا يُرفض أبداً.
//   • فوق `diffmax` سببٌ مكتوب؛
//   • فوق `critdiff` اعتمادُ مديرٍ آخر عبر `ManagerApprovalDialog`:
//     الإلغاءُ/الفشل ⇒ لا إغلاق ويبقى العدُّ للتعديل وإعادة المحاولة؛
//   • بلا حدٍّ حرجٍ (الافتراضيّ) ⇒ لا اعتماد.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/manager_approval_provider.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart';
import 'package:picpos_erp/services/approval/manager_approval_flow.dart';
import 'package:picpos_erp/services/login_rate_limiter.dart';
import 'package:picpos_erp/services/manager_approval_cache.dart';

const _requesterId = 5;

Role _role(String name, {required bool system}) => Role(
      id: 2,
      name: name,
      description: null,
      isSystemRole: system,
      globalId: null,
      createdAt: DateTime(2026, 1, 1),
      rowVersion: 1,
    );

User _user() => User(
      id: _requesterId,
      username: 'closer',
      displayName: 'المُغلِق',
      passwordHash: 'h',
      passwordSalt: 's',
      roleId: 2,
      isActive: true,
      isLocked: false,
      pin: null,
      defaultScreen: 'pos',
      discountLimitIsPercent: true,
      forcePasswordChange: false,
      createdAt: DateTime(2026, 1, 1),
      rowVersion: 1,
    );

class _Auth extends AuthNotifier {
  _Auth(this.role);
  final Role role;

  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: UserWithRole(user: _user(), role: role),
      );
}

class _NoWire implements ApprovalWirePort {
  @override
  Future<ApprovalWireResult> grant(Map<String, dynamic> body) =>
      throw UnimplementedError('standalone: no main server');
}

class _Local implements LocalApproverPort {
  @override
  Future<LocalApprover?> authenticate(String input) async => switch (input) {
        'boss' => const LocalApprover(
            id: 12, name: 'المدير نادر', permissions: ['system_admin']),
        'me' => const LocalApprover(
            id: _requesterId, name: 'المُغلِق', permissions: ['system_admin']),
        _ => null,
      };
}

class _Closing extends PosClosingController {
  int calls = 0;
  String? reason;
  String? approvedBy;
  double? undeliveredCash;

  @override
  PosClosingState build() => const PosClosingState(
        isLoading: false,
        aggregates: ShiftClosingAggregates(openingBalance: 1000),
      );

  @override
  Future<bool> handleClosing({
    String password = '',
    String cardCode = '',
    String? varianceReason,
    String? varianceApprovedBy,
    bool printReport = true,
  }) async {
    calls++;
    reason = varianceReason;
    approvedBy = varianceApprovedBy;
    if (undeliveredCash != null) {
      state = state.copyWith(cashNotDeliveredAmount: undeliveredCash,
          cashNotDeliveredReason: 'الصندوق الرئيسي غير موجود');
    }
    return true;
  }
}

void main() {
  Future<_Closing> open(
    WidgetTester tester, {
    required Map<String, String> policy,
    bool admin = true,
  }) async {
    tester.view.physicalSize = const Size(1400, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LoginRateLimiter.reset();
    ManagerApprovalCache.instance.clear();
    final closing = _Closing();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(() => _Auth(
              admin ? _role('مدير النظام', system: true) : _role('كاشير', system: false))),
          currentUserPermissionsProvider.overrideWith((ref) async => []),
          quickSalePolicyProvider.overrideWith(
            (ref) async => QuickSalePolicyValues({
              'pos_blind_close': 'false',
              ...policy,
            }),
          ),
          posClosingControllerProvider.overrideWith(() => closing),
          managerApprovalFlowProvider.overrideWithValue(ManagerApprovalFlow(
            wire: _NoWire(),
            local: _Local(),
            requesterId: () => _requesterId,
            isClientMode: () => false,
            isMirror: () => false,
          )),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) =>
                      const PicposCashierClosingDialog(logoutAfterClose: false),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return closing;
  }

  Future<void> enterCash(WidgetTester tester, String v) async {
    await tester.enterText(find.byType(TextField).first, v);
    await tester.pumpAndSettle();
  }

  Future<void> tapClose(WidgetTester tester) async {
    await tester.tap(find.text('تأكيد إغلاق الوردية'));
    await tester.pumpAndSettle();
  }

  Future<void> answerReason(WidgetTester tester, String text) async {
    await tester.enterText(find.widgetWithText(TextField, 'سبب الفرق'), text);
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
  }

  Future<void> typeApproverPassword(WidgetTester tester, String pw) async {
    await tester.enterText(
        find.byKey(const ValueKey('managerApprovalPassword')), pw);
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  const both = {
    'pos_shift_diff_threshold': '1', // ٢٠
    'pos_shift_critical_threshold': '1', // ١٠٠
  };

  for (final amount in <double?>[22.75, null]) {
    testWidgets('ALERT-371 close warning for undelivered cash $amount', (tester) async {
      final closing = await open(tester, policy: {});
      closing.undeliveredCash = amount;
      await enterCash(tester, '1000');
      await tapClose(tester);
      expect(find.textContaining('لم يُسلَّم النقد'),
          amount == null ? findsNothing : findsOneWidget);
      if (amount == null) await settle(tester);
    });
  }

  testWidgets('الشريحةُ والملاحظةُ التوضيحيّة تظهران ولا رفضَ في النص',
      (tester) async {
    await open(tester, policy: both);
    await enterCash(tester, '700'); // عجز ٣٠٠
    expect(find.byKey(const ValueKey('shiftVarianceNote')), findsOneWidget);
    expect(find.textContaining('فوق الحد الحرج موافقة مدير'), findsOneWidget);
    expect(find.text('فرق حرج — يلزم سبب وموافقة مدير'), findsOneWidget);
    expect(find.textContaining('رُفض'), findsNothing);
  });

  testWidgets('فوق الحد الحرج: رفضُ الاعتماد لا يُغلق ثم تنجح المحاولةُ التالية',
      (tester) async {
    final closing = await open(tester, policy: both);
    await enterCash(tester, '700'); // عجز ٣٠٠ > ٢٠ و> ١٠٠

    // المحاولة ١: سبب ثم اعتمادٌ بكلمة خاطئة ثم إلغاء.
    await tapClose(tester);
    await answerReason(tester, 'عجز في الدرج');
    expect(find.text('تصريح المسؤول مطلوب'), findsOneWidget);
    await typeApproverPassword(tester, 'wrong');
    expect(find.text('كلمة المرور غير صحيحة'), findsOneWidget);
    expect(closing.calls, 0, reason: 'اعتمادٌ فاشلٌ ⇒ لا إغلاق');
    await tester.tap(find.text('إلغاء').last); // يلغي حوار الاعتماد
    await tester.pumpAndSettle();
    expect(closing.calls, 0);
    expect(find.byType(PicposCashierClosingDialog), findsOneWidget,
        reason: 'يبقى الحوارُ ليعدّل الكاشيرُ العدَّ');
    expect(
      tester
          .widget<TextField>(find.byType(TextField).first)
          .controller!
          .text,
      '700',
      reason: 'لا يضيع ما أُدخل',
    );

    // المحاولة ٢: اعتمادٌ ذاتيٌّ مرفوضٌ دائماً (مديرٌ يغلق يحتاج مديراً آخر).
    await tapClose(tester);
    await answerReason(tester, 'عجز في الدرج');
    await typeApproverPassword(tester, 'me');
    expect(
      find.textContaining('لا يمكنك الموافقة على إجراءٍ طلبتَه بنفسك'),
      findsOneWidget,
    );
    expect(closing.calls, 0);
    await tester.tap(find.text('إلغاء').last);
    await tester.pumpAndSettle();

    // المحاولة ٣: مديرٌ آخر يعتمد ⇒ يُغلَق ويصل اسمُه للمتحكّم.
    await tapClose(tester);
    await answerReason(tester, 'عجز في الدرج');
    await typeApproverPassword(tester, 'boss');
    expect(closing.calls, 1);
    expect(closing.reason, 'عجز في الدرج');
    expect(closing.approvedBy, 'المدير نادر');
    await settle(tester);
  });

  testWidgets('بلا حدٍّ حرجٍ (الافتراضيّ): سببٌ فقط، ولا حوارَ اعتماد',
      (tester) async {
    final closing =
        await open(tester, policy: {'pos_shift_diff_threshold': '1'});
    await enterCash(tester, '700');
    await tapClose(tester);
    await answerReason(tester, 'سبب مكتوب');

    expect(find.text('تصريح المسؤول مطلوب'), findsNothing);
    expect(closing.calls, 1);
    expect(closing.reason, 'سبب مكتوب');
    expect(closing.approvedBy, isNull);
    await settle(tester);
  });

  testWidgets('فرقٌ ضمن diffmax: لا سببَ ولا اعتماد ويُغلَق مباشرة',
      (tester) async {
    final closing = await open(tester, policy: both);
    await enterCash(tester, '990'); // عجز ١٠ < ٢٠
    await tapClose(tester);

    expect(find.text('تصريح المسؤول مطلوب'), findsNothing);
    expect(find.widgetWithText(TextField, 'سبب الفرق'), findsNothing);
    expect(closing.calls, 1);
    expect(closing.reason, isNull);
    expect(closing.approvedBy, isNull);
    await settle(tester);
  });

  testWidgets('فوق diffmax وتحت الحرج: سببٌ بلا اعتماد', (tester) async {
    final closing = await open(tester, policy: {
      'pos_shift_diff_threshold': '1', // ٢٠
      'pos_shift_critical_threshold': '2', // ٥٠٠
    });
    await enterCash(tester, '700'); // عجز ٣٠٠
    await tapClose(tester);
    await answerReason(tester, 'سبب');

    expect(find.text('تصريح المسؤول مطلوب'), findsNothing);
    expect(closing.calls, 1);
    expect(closing.approvedBy, isNull);
    await settle(tester);
  });

  testWidgets('إغلاقٌ سريعٌ لكاشير (بلا عدّ): الفرقُ صفرٌ فلا سببَ ولا اعتماد',
      (tester) async {
    final closing = await open(tester, policy: both, admin: false);
    await tester.tap(find.text('إغلاق سريع'));
    await tester.pumpAndSettle();
    await tapClose(tester);

    expect(find.text('تصريح المسؤول مطلوب'), findsNothing);
    expect(closing.calls, 1,
        reason: 'المتحكّمُ يستبدل الفعليَّ بالمتوقَّع في الإغلاق السريع');
    expect(closing.approvedBy, isNull);
    await settle(tester);
  });
}
