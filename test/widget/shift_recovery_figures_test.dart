// العيب 376 (الدفعة A): حوار الإغلاق القسري يعرض الرصيد الافتتاحي والمقبوضات
// والمدفوعات والمتوقع من نفس مصدر التسوية، ويحذّر عند المتوقع السالب، ولا
// يقبل سبباً أقصر من 3 أحرف.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/shift_recovery_provider.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/shift_recovery_dialog.dart';

const _warning =
    'المتوقع سالب: مرتجعات نقدية فاقت المقبوض في هذه الوردية؛ راجع قبل العدّ';

ShiftData _shift() => ShiftData(
  id: 7,
  userId: 2,
  startTime: DateTime(2026),
  openingBalance: 5,
  status: 'needs_reconciliation',
);

Future<List<(int, double, String)>> _pump(
  WidgetTester tester,
  ShiftRecoveryFigures figures,
) async {
  final closed = <(int, double, String)>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        recoverableShiftsProvider.overrideWith((ref) async => [_shift()]),
        shiftRecoveryFiguresProvider.overrideWith((ref, id) async => figures),
        shiftRecoveryCloseProvider.overrideWithValue((s, cash, reason) async {
          closed.add((s.id, cash, reason));
        }),
      ],
      child: const MaterialApp(home: Scaffold(body: ShiftRecoveryDialog())),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byType(DropdownButtonFormField<ShiftData>));
  await tester.pumpAndSettle();
  await tester.tap(find.text('#7 — المستخدم #2').last);
  await tester.pumpAndSettle();
  return closed;
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  testWidgets('the four figures show and no warning when expected is positive', (
    tester,
  ) async {
    await _pump(
      tester,
      const ShiftRecoveryFigures(
        opening: 5,
        receipts: 20,
        payments: 8,
        expected: 17,
      ),
    );
    expect(find.text('الرصيد الافتتاحي'), findsOneWidget);
    expect(find.text('المقبوضات'), findsOneWidget);
    expect(find.text('المدفوعات'), findsOneWidget);
    expect(find.text('المتوقع'), findsOneWidget);
    expect(_text(tester, 'recovery_opening'), contains('5.0'));
    expect(_text(tester, 'recovery_receipts'), contains('20.0'));
    expect(_text(tester, 'recovery_payments'), contains('8.0'));
    expect(_text(tester, 'recovery_expected'), contains('17.0'));
    expect(find.text(_warning), findsNothing);
  });

  testWidgets('a negative expected shows the coloured warning', (tester) async {
    await _pump(
      tester,
      const ShiftRecoveryFigures(
        opening: 0,
        receipts: 0,
        payments: 10,
        expected: -10,
      ),
    );
    expect(_text(tester, 'recovery_expected'), contains('-10.0'));
    expect(find.text(_warning), findsOneWidget);
    expect(find.byKey(const Key('recovery_negative_warning')), findsOneWidget);
  });

  testWidgets('an empty or too short reason never reaches the close call', (
    tester,
  ) async {
    final closed = await _pump(
      tester,
      const ShiftRecoveryFigures(
        opening: 0,
        receipts: 0,
        payments: 0,
        expected: 0,
      ),
    );
    await tester.enterText(find.byType(TextFormField).at(0), '0');
    for (final reason in ['', '  ', 'ab', ' a ']) {
      await tester.enterText(find.byType(TextFormField).at(1), reason);
      await tester.tap(find.text('إغلاق بعد العدّ الفعلي'));
      await tester.pumpAndSettle();
      expect(closed, isEmpty, reason: '"$reason" must be refused');
    }
    await tester.enterText(find.byType(TextFormField).at(1), ' abc ');
    await tester.tap(find.text('إغلاق بعد العدّ الفعلي'));
    await tester.pumpAndSettle();
    expect(closed, [(7, 0.0, 'abc')]);
  });

  group('figures come from the settlement scope', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    test('the DAO refuses a force-close reason shorter than 3 characters', () async {
      for (final reason in ['', ' ', 'ab', ' a ']) {
        expect(() => db.forceCloseShift(1, 1, 0, reason), throwsArgumentError);
      }
    });

    test('a cash return in an empty drawer is -10 and equals computeShiftDrawerScope', () async {
      final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'r', isSystemRole: const Value(false)),
      );
      final owner = await db.createUser(
        username: 'owner', password: 'x', displayName: 'Owner', roleId: role,
      );
      final safe = await db.into(db.safes).insert(
        SafesCompanion.insert(name: 'drawer', safeType: const Value('cash')),
      );
      final start = DateTime.now().subtract(const Duration(hours: 1));
      final shiftId = await db.into(db.shifts).insert(
        ShiftsCompanion.insert(userId: owner, startTime: start, status: 'open'),
      );
      await db.into(db.safeTransactions).insert(
        SafeTransactionsCompanion.insert(
          voucherNumber: 'RET-1', safeId: safe, transactionType: 'payment',
          category: 'sales_return', amount: 10, balanceAfter: -10,
          userId: Value(owner),
          createdAt: Value(start.add(const Duration(minutes: 5))),
        ),
      );
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      final figures = await container.read(
        shiftRecoveryFiguresProvider(shiftId).future,
      );
      final shift = await (db.select(db.shifts)
            ..where((s) => s.id.equals(shiftId)))
          .getSingle();
      final scope = await db.computeShiftDrawerScope(shift, DateTime.now());
      expect(figures.expected, scope.expectedCash);
      expect(figures.expected, -10);
      expect(figures.opening, 0);
      expect(figures.receipts, 0);
      expect(figures.payments, 10);
      expect(figures.expectedNegative, isTrue);
    });
  });
}
