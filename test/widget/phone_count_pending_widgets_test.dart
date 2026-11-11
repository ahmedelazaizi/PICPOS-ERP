// T2: «بانتظار الاعتماد» list + review dialog of the desktop cycle count.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/phone_count_models.dart';
import 'package:picpos_erp/domain/repositories/cycle_count_repository.dart';
import 'package:picpos_erp/presentation/cycle_count_picpos/widgets/phone_count_pending_widgets.dart';

class _Repo implements ICycleCountRepository {
  _Repo(this.review);
  final PhoneCountReview review;
  final calls = <String>[];
  Object? finalizeError;

  @override
  Future<PhoneCountReview> getPhoneCountReview(int userId, int taskId) async => review;
  @override
  Future<int> requestPhoneRecount(int userId, int taskId, {String? reason}) async {
    calls.add('recount:$reason');
    return 1;
  }

  @override
  Future<void> finalizeCycleCountTask(int taskId, {int? approverUserId}) async {
    calls.add('approve:$taskId:$approverUserId');
    if (finalizeError != null) throw finalizeError!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

PhoneCountSummary _summary({bool recount = false, double qty = -1, double value = -16}) => PhoneCountSummary(
      taskId: 7,
      ref: 'T7',
      warehouseId: 1,
      warehouseName: 'Main',
      taskDate: DateTime(2026, 11, 1),
      submittedAt: DateTime(2026, 11, 2, 9, 30),
      counterNames: const ['Ali', 'Omar'],
      passes: 2,
      lineCount: 2,
      varianceQty: qty,
      varianceValue: value,
      absVarianceValue: 24,
      recountNeeded: recount,
      readyForApproval: !recount,
    );

PhoneCountReview _review({bool recount = false}) => PhoneCountReview(_summary(recount: recount), const [
      PhoneCountLine(productId: 1, name: 'Rice', expected: 10, counted: 8, unitCost: 10, movementsSinceCount: 0),
      PhoneCountLine(productId: 2, name: 'Milk', expected: 5, counted: 6, unitCost: 4, movementsSinceCount: 0),
    ]);

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('pending list', () {
    testWidgets('shows warehouse, counters, lines, variance qty and value', (t) async {
      PhoneCountSummary? opened;
      await t.pumpWidget(_host(PhoneCountPendingList(items: [_summary()], onReview: (s) => opened = s, onRefresh: () async {})));
      expect(find.textContaining('Main'), findsOneWidget);
      expect(find.textContaining('Ali، Omar'), findsOneWidget);
      expect(find.textContaining('2'), findsWidgets);
      expect(find.textContaining('-1.00'), findsOneWidget);
      expect(find.textContaining('-16.00'), findsOneWidget);
      await t.tap(find.byKey(const Key('cc.pending.review.7')));
      expect(opened?.taskId, 7);
    });

    testWidgets('flags a count that still needs a second pass', (t) async {
      await t.pumpWidget(_host(PhoneCountPendingList(items: [_summary(recount: true)], onReview: (_) {}, onRefresh: () async {})));
      expect(find.text('يلزم عدّ ثانٍ'), findsOneWidget);
    });

    testWidgets('empty state', (t) async {
      await t.pumpWidget(_host(PhoneCountPendingList(items: const [], onReview: (_) {}, onRefresh: () async {})));
      expect(find.byKey(const Key('cc.pending.empty')), findsOneWidget);
    });
  });

  group('review dialog', () {
    Future<_Repo> open(WidgetTester t, {bool canApprove = true, bool recount = false}) async {
      final repo = _Repo(_review(recount: recount));
      t.view.physicalSize = const Size(1400, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showDialog<String>(
                  context: c,
                  builder: (_) => PhoneCountReviewDialog(repo: repo, userId: 5, taskId: 7, canApprove: canApprove),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return repo;
    }

    testWidgets('variance math per line and in total', (t) async {
      await open(t);
      // rice 8-10 = -2 (-20.00), milk 6-5 = +1 (+4.00)
      expect(find.text('-2.00'), findsOneWidget);
      expect(find.text('-20.00'), findsOneWidget);
      expect(find.text('+1.00'), findsOneWidget);
      expect(find.text('+4.00'), findsOneWidget);
      expect(find.byKey(const Key('cc.review.totals')), findsOneWidget);
    });

    testWidgets('approve calls the finalize path with the approver and closes', (t) async {
      final repo = await open(t);
      await t.tap(find.byKey(const Key('cc.review.approve')));
      await t.pumpAndSettle();
      expect(repo.calls, ['approve:7:5']);
      expect(find.byType(PhoneCountReviewDialog), findsNothing);
    });

    testWidgets('recount sends the comment as the reason', (t) async {
      final repo = await open(t);
      await t.enterText(find.byKey(const Key('cc.review.comment')), 'check aisle 3');
      await t.tap(find.byKey(const Key('cc.review.recount')));
      await t.pumpAndSettle();
      expect(repo.calls, ['recount:check aisle 3']);
    });

    testWidgets('without the approve permission both actions are disabled', (t) async {
      await open(t, canApprove: false);
      expect(t.widget<FilledButton>(find.byKey(const Key('cc.review.approve'))).onPressed, isNull);
      expect(t.widget<OutlinedButton>(find.byKey(const Key('cc.review.recount'))).onPressed, isNull);
    });

    testWidgets('a count that needs a second pass cannot be approved, only recounted', (t) async {
      await open(t, recount: true);
      expect(find.byKey(const Key('cc.review.recountNeeded')), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('cc.review.approve'))).onPressed, isNull);
      expect(t.widget<OutlinedButton>(find.byKey(const Key('cc.review.recount'))).onPressed, isNotNull);
    });

    testWidgets('a refusal from the service is shown and the dialog stays open', (t) async {
      final repo = await open(t);
      repo.finalizeError = Exception('لا يعتمد الجرد من عدّه');
      await t.tap(find.byKey(const Key('cc.review.approve')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('cc.review.error')), findsOneWidget);
      expect(find.byType(PhoneCountReviewDialog), findsOneWidget);
    });
  });
}
