import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_notification_provider.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart';
import 'package:picpos_erp/services/cash_drawer_service.dart';
import 'package:picpos_erp/services/cash_drawer_service_io.dart';

void main() {
  for (final accepted in [false, true]) {
    testWidgets(
      'AUD-F01 close result $accepted controls dialog, success toast, and sign-out',
      (tester) async {
        final auth = _TestAuthNotifier();
        var pulses = 0;
        CashDrawerService.debugFactory = () => CashDrawerServiceIO();
        CashDrawerServiceIO.rawSink = (printer, bytes) async {
          pulses++;
          return true;
        };
        addTearDown(() {
          CashDrawerService.debugFactory = null;
          CashDrawerServiceIO.rawSink = null;
        });
        final closing = _TestClosingController(accepted);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(() => auth),
              settingsRepositoryProvider.overrideWithValue(_FakeSettings()),
              currentUserPermissionsProvider.overrideWith((ref) async => []),
              quickSalePolicyProvider.overrideWith(
                (ref) async => const QuickSalePolicyValues({
                  'pos_shift_diff_threshold': '3',
                }),
              ),
              posClosingControllerProvider.overrideWith(() => closing),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const PicposCashierClosingDialog(),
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
        await tester.tap(find.text('إغلاق سريع'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تأكيد إغلاق الوردية'));
        await tester.pumpAndSettle();
        expect(closing.closeCalls, 1);
        // الدرجُ بعد الإغلاق الناجح مرةً واحدة، ولا شيء عند الرفض.
        expect(pulses, accepted ? 1 : 0);

        if (accepted) {
          expect(find.byType(PicposCashierClosingDialog), findsNothing);
          final notifications = ProviderScope.containerOf(
            tester.element(find.byType(MaterialApp)),
            listen: false,
          ).read(posNotificationsProvider);
          expect(
            notifications.any((entry) => entry.message.contains('تم إغلاق الوردية')),
            isTrue,
          );
          expect(auth.signedOut, isTrue);
        } else {
          expect(find.byType(PicposCashierClosingDialog), findsOneWidget);
          // تحديثٌ مقصود (قرار المالك: الفرق لا يُرفض): كان النصُّ «رُفض ...
          // لأن فرق النقد يتجاوز الحد». المتحكّمُ لم يعد يعيد false بسبب
          // الفرق؛ وإن عاد false لأيّ سببٍ آخر يبقى الحوارُ مفتوحاً برسالةٍ
          // محايدةٍ لا تتّهم الفرق.
          expect(
            find.text('لم تُغلق الوردية — راجع المبالغ وأعد المحاولة.'),
            findsOneWidget,
          );
          expect(find.textContaining('رُفض إغلاق الوردية'), findsNothing);
          expect(auth.signedOut, isFalse);
        }
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
    );
  }
}

class _FakeSettings implements ISettingsRepository {
  @override
  Future<String?> getSetting(String key) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestClosingController extends PosClosingController {
  _TestClosingController(this.accepted);

  final bool accepted;
  int closeCalls = 0;

  @override
  PosClosingState build() => PosClosingState(
        isLoading: false,
        aggregates: ShiftClosingAggregates(
          openingBalance: accepted ? 0 : 100,
        ),
      );

  @override
  Future<bool> handleClosing({
    String password = '',
    String cardCode = '',
    String? varianceReason,
    String? varianceApprovedBy,
    bool printReport = true,
  }) async {
    closeCalls++;
    return accepted;
  }
}

class _TestAuthNotifier extends AuthNotifier {
  bool signedOut = false;

  @override
  AuthState build() => const AuthState();

  @override
  void logout() {
    signedOut = true;
  }
}
