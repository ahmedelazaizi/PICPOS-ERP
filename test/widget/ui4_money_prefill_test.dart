// UI-4: حقلُ المبلغ يُعبّأ بخانات العملة، فالحفظُ دون تعديلٍ لا يقرّب المخزَّن.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/hr_employee_file.dart';
import 'package:picpos_erp/presentation/distribution_picpos/screens/dm_reps_tab.dart';
import 'package:picpos_erp/presentation/hr_picpos/screens/employee_file_form.dart';
import 'package:picpos_erp/presentation/screens/budget_details_dialog.dart';
import 'package:picpos_erp/presentation/screens/widgets/dialogs/opex_category_edit_dialog.dart';

void main() {
  test('الراتب والبدل بثلاث خانات يعودان من النموذج كما خُزِّنا', () {
    final form = EmployeeFileForm(
      const EmployeeProfile(name: 'موظف', basicSalary: 450.125),
      allowances: const [
        EmployeeAllowance(name: 'نقل', amount: 25.375),
        EmployeeAllowance(
            name: 'سكن', amount: 12.5, type: AllowanceType.percent),
      ],
    );
    addTearDown(form.dispose);

    expect(form.toProfile().basicSalary, 450.125);
    expect(form.toAllowances().map((a) => a.amount), [25.375, 12.5]);
  });

  group('الحوارات', () {
    late AppDatabase db;

    Future<T> io<T>(WidgetTester tester, Future<T> Function() body) async =>
        (await tester.runAsync(body)) as T;

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    void openDatabase(WidgetTester tester) {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      db = AppDatabase.forTesting();
      addTearDown(() => tester.runAsync(db.close));
    }

    Future<void> pumpOpener(WidgetTester tester,
        void Function(BuildContext context, WidgetRef ref) open) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => open(context, ref),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
    }

    String fieldText(WidgetTester tester, Finder field) =>
        tester.widget<TextField>(field).controller!.text;

    testWidgets('تسليمُ العهدة يُعبّأ برصيدها كاملاً', (tester) async {
      openDatabase(tester);
      final rep = await io(tester, () async {
        await db.getBranches();
        final employee = await db
            .into(db.employees)
            .insert(EmployeesCompanion.insert(name: 'مندوب'));
        final van = await db
            .into(db.warehouses)
            .insert(WarehousesCompanion.insert(name: 'سيارة'));
        final custody = await db.into(db.safes).insert(SafesCompanion.insert(
            name: 'عهدة', balance: const Value(10.125)));
        await db.saveRepResources(
            employeeId: employee,
            vanWarehouseId: van,
            custodySafeId: custody);
        return employee;
      });

      await pumpOpener(tester,
          (context, ref) => showDmHandoverDialog(context, ref,
              repEmployeeId: rep));

      expect(fieldText(tester, find.byType(TextField)), '10.125');
    });

    testWidgets('حفظُ الموازنة دون تعديلٍ يُبقي المبلغ المخطط', (tester) async {
      openDatabase(tester);
      final budget = await io(tester, () async {
        final year = (await db.select(db.fiscalYears).get()).first;
        final account = (await db.select(db.accounts).get()).first;
        final id = await db.createBudget(
            fiscalYearId: year.id,
            accountId: account.id,
            annualAmount: 121.5);
        await db.update(db.budgetLines).write(
            const BudgetLinesCompanion(plannedAmount: Value(10.125)));
        return (await db.getBudgetsForYear(year.id))
            .singleWhere((b) => b.id == id);
      });

      await pumpOpener(
          tester,
          (context, ref) => showDialog<bool>(
              context: context,
              builder: (_) => BudgetDetailsDialog(budget: budget)));
      expect(fieldText(tester, find.byType(TextField).first), '10.125');

      // تعديلٌ بخمسة فلوس يُحفَظ، والسطورُ التي لم تُلمس تبقى.
      await tester.enterText(find.byType(TextField).first, '10.130');
      await tester.tap(find.text('حفظ التعديلات'));
      await settle(tester);

      final lines =
          await io(tester, () => db.getBudgetLines(budget.id));
      expect(lines.first.plannedAmount, 10.130);
      expect(lines.skip(1).map((l) => l.plannedAmount).toSet(), {10.125});
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('معدّلُ فئة المصروف يُعبّأ كاملاً', (tester) async {
      openDatabase(tester);
      // خطُّ الاختبار أعرضُ من القائمة المنسدلة في هذا الحوار؛ ليس موضوعَ الاختبار.
      tester.platformDispatcher.textScaleFactorTestValue = 0.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final category = await io(tester, () async {
        final id = await db.into(db.opExpenseCategories).insert(
            OpExpenseCategoriesCompanion.insert(
                name: 'كهرباء',
                type: const Value('variable'),
                allocationMethod: const Value('per_unit'),
                defaultRate: const Value(0.125)));
        return (db.select(db.opExpenseCategories)
              ..where((c) => c.id.equals(id)))
            .getSingle();
      });

      await pumpOpener(
          tester,
          (context, ref) => showDialog<bool>(
              context: context,
              builder: (_) => OpexCategoryEditDialog(existing: category)));

      expect(
          tester
              .widgetList<EditableText>(find.byType(EditableText))
              .map((e) => e.controller.text),
          contains('0.125'));
    });
  });
}
