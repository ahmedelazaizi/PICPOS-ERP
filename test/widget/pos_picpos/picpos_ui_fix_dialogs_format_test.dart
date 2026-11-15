// DEFECT-051/052/053/059 — widget-level proofs (real PicPos theme).
//   051: reports hub KPI cards show JOD with 3 decimals (see also
//        reports_picpos_kpi_currency_test.dart);
//   052: the shift-close dialog follows the theme (no white card in dark mode,
//        a visible title) in RTL/LTR x light/dark;
//   053: one money/quantity format (symbol follows the UI language, quantity
//        «1» not «1.0», Latin digits);
//   059: no raw `**`, no doubled required marker, invoice reference isolated
//        as ONE LTR unit.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_cash_tendering_dialog.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart';
import 'package:picpos_erp/presentation/widgets/bold_markup_spans.dart';
import 'package:picpos_erp/presentation/widgets/invoice_ref_text.dart';
import 'package:picpos_erp/presentation/widgets/plain_number_text.dart';
import 'package:picpos_erp/presentation/widgets/searchable_dropdown.dart';

import '../../helpers/real_cairo_font.dart';
import '../../support/contrast_audit.dart';

class _Auth extends AuthNotifier {
  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: UserWithRole(
          user: User(
            id: 5,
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
          ),
          role: Role(
            id: 2,
            name: 'مدير النظام',
            description: null,
            isSystemRole: true,
            globalId: null,
            createdAt: DateTime(2026, 1, 1),
            rowVersion: 1,
          ),
        ),
      );
}

class _Closing extends PosClosingController {
  @override
  PosClosingState build() => const PosClosingState(
        isLoading: false,
        aggregates: ShiftClosingAggregates(openingBalance: 1000),
      );
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  setUpAll(loadRealCairoFont);

  group('DEFECT-052 — shift-close dialog follows the theme', () {
    for (final dir in TextDirection.values) {
      for (final b in Brightness.values) {
        testWidgets('${dir.name} ${b.name}: visible title, themed surface, '
            'no overflow', (tester) async {
          tester.view.physicalSize = const Size(1366, 768);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final overflows = <String>[];
          final previous = FlutterError.onError;
          FlutterError.onError = (d) {
            if (d.toString().contains('overflowed')) {
              overflows.add(d.toString().split('\n').first);
            } else {
              previous?.call(d);
            }
          };
          addTearDown(() => FlutterError.onError = previous);

          await tester.pumpWidget(auditApp(
            brightness: b,
            direction: dir,
            overrides: [
              authProvider.overrideWith(_Auth.new),
              currentUserPermissionsProvider.overrideWith((ref) async => []),
              quickSalePolicyProvider.overrideWith((ref) async =>
                  QuickSalePolicyValues({'pos_blind_close': 'false'})),
              posClosingControllerProvider.overrideWith(_Closing.new),
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const PicposCashierClosingDialog(
                        logoutAfterClose: false),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ));
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();

          final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
          final surface = dialog.backgroundColor!;
          final title = tester.widget<Text>(find.text('إغلاق الوردية'));
          expect(_contrast(title.style!.color!, surface), greaterThan(4.5),
              reason: 'the title must be readable on the dialog surface');
          if (b == Brightness.dark) {
            expect(surface.computeLuminance(), lessThan(0.2),
                reason: 'a white dialog inside the dark theme');
          }
          expect(overflows, isEmpty, reason: overflows.join('\n'));
        });
      }
    }
  });

  group('DEFECT-053 — one money / quantity format', () {
    test('quantity is «1» not «1.0», Latin digits, trimmed fractions', () {
      expect(plainQuantity(1), '1');
      expect(plainQuantity(1.0), '1');
      expect(plainQuantity(2.250), '2.25');
      expect(plainQuantity(0.46), '0.46');
      expect(plainQuantity(1.5), '1.5');
      expect(plainQuantity(1.5), isNot(contains('١')));
    });

    for (final b in Brightness.values) {
      testWidgets('cash tendering shows the same symbol as the cart (${b.name})',
          (tester) async {
        tester.view.physicalSize = const Size(1366, 768);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(auditApp(
          brightness: b,
          home: const Scaffold(body: PosCashTenderingDialog(totalAmount: 5.75)),
        ));
        await tester.pump();
        final symbol = AppConstants.currencySymbol;
        expect(symbol, isNot('JOD'), reason: 'Arabic UI shows «د.أ» everywhere');
        expect(find.textContaining('JOD'), findsNothing);
        expect(find.textContaining(symbol), findsWidgets);
      });
    }
  });

  group('DEFECT-059 — raw markup / bidi', () {
    test('bold markers never reach the screen', () {
      final spans = boldMarkupSpans('الافتراضُ هنا **مطفأٌ** كما في المستودع');
      final plain = spans.map((s) => (s as TextSpan).text).join();
      expect(plain, 'الافتراضُ هنا مطفأٌ كما في المستودع');
      expect(plain, isNot(contains('*')));
      final bold = spans.whereType<TextSpan>().where(
          (s) => s.style?.fontWeight == FontWeight.w800);
      expect(bold.single.text, 'مطفأٌ');
    });

    test('invoice reference is one LTR-isolated unit with the hash inside', () {
      expect(invoiceRefLtr('SINV-1'), '\u200E#SINV-1\u200E');
    });

    testWidgets('required dropdown label has exactly one marker (RTL)',
        (tester) async {
      await tester.pumpWidget(auditApp(
        brightness: Brightness.light,
        home: Scaffold(
          body: SearchableDropdown<String>(
            items: const ['أ'],
            labelBuilder: (s) => s,
            onChanged: (_) {},
            label: 'العميل *', // legacy label with its own marker
            isRequired: true,
          ),
        ),
      ));
      expect(find.text('العميل *'), findsOneWidget);
      expect(find.text('العميل * *'), findsNothing);
      await tester.pumpWidget(auditApp(
        brightness: Brightness.light,
        home: Scaffold(
          body: SearchableDropdown<String>(
            items: const ['أ'],
            labelBuilder: (s) => s,
            onChanged: (_) {},
            label: 'العميل',
            isRequired: true,
          ),
        ),
      ));
      expect(find.text('العميل *'), findsOneWidget);
    });
  });
}