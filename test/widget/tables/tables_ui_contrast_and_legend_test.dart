// ألوانُ واجهة الطاولات: تباينٌ ≥ 4.5:1 رقمياً (نفس مساعد `contrast_audit`)
// في الفاتح والداكن لكلّ حالة، وبطاقةٌ تعرض (الاسم/الحالة/المدّة/الإجمالي/
// الضيوف)، وصفُّ الدلالة بالعدّادات، ولا فيضانَ عند 1024/1366/1920، وRTL.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' show TableOrder, RestaurantTable;
import 'package:picpos_erp/core/theme/table_status_style.dart';
import 'package:picpos_erp/domain/models/table_status.dart';
import 'package:picpos_erp/domain/repositories/restaurant_repository.dart';
import 'package:picpos_erp/presentation/screens/tables/providers/tables_state_provider.dart';
import 'package:picpos_erp/presentation/screens/tables/widgets/table_card.dart';
import 'package:picpos_erp/presentation/tables_picpos/widgets/tables_legend_row.dart';

import '../../support/contrast_audit.dart';

final _now = DateTime.now();

RestaurantTable _table(int id, String status, {int capacity = 4}) =>
    RestaurantTable(
      id: id,
      sectionId: 1,
      name: 'T$id',
      capacity: capacity,
      status: status,
      x: 0,
      y: 0,
      shape: 'square',
      lastStatusAt: _now.subtract(const Duration(minutes: 75)),
      isActive: true,
      createdAt: _now,
      rowVersion: 0,
      rotation: 0,
    );

class _Repo implements IRestaurantRepository {
  @override
  Future<TableOrder?> getActiveOrderForTable(int tableId) async => TableOrder(
        id: tableId,
        tableId: tableId,
        status: 'open',
        total: 123.5,
        guestCount: 3,
        discountValue: 0,
        taxEnabled: false,
        taxRate: 0,
        paidAmount: 0,
        openedAt: _now,
        rowVersion: 0,
        serviceRate: 0,
      );
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

const _statuses = [
  TableStatus.available,
  TableStatus.occupied,
  TableStatus.paid,
  TableStatus.reserved,
  TableStatus.outOfService,
  'cleaning',
];

Widget _board({int? selectedId}) {
  final tables = [
    for (var i = 0; i < _statuses.length; i++) _table(i + 1, _statuses[i]),
  ];
  return Consumer(builder: (context, ref, _) {
    if (selectedId != null) {
      Future.microtask(
          () => ref.read(tablesUIProvider.notifier).selectTable(selectedId));
    }
    return Scaffold(
      body: Column(
        children: [
          TablesLegendRow(
            counts: countByStatus([for (final t in tables) t.status]),
            selected: null,
            onSelect: (_) {},
          ),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: tables.length,
              itemBuilder: (_, i) => TableCard(
                table: tables[i],
                restaurantRepo: _Repo(),
                onInteraction: (_) {},
                sectionName: 'الصالة',
              ),
            ),
          ),
        ],
      ),
    );
  });
}

void main() {
  test('تباينُ كلّ طقم حالة ≥ 4.5:1 رقمياً (فاتح وداكن) وكلُّ حالةٍ متميّزة', () {
    for (final b in Brightness.values) {
      final fills = <Color>{};
      for (final s in _statuses) {
        final st = TableStatusStyle.of(b, s);
        expect(contrastRatio(st.foreground, st.fill), greaterThanOrEqualTo(4.5),
            reason: '$s/$b نصٌّ على التعبئة');
        expect(
            contrastRatio(st.foreground, st.badgeFill), greaterThanOrEqualTo(4.5),
            reason: '$s/$b نصٌّ على الشارة');
        // الإطارُ مكوّنٌ رسوميّ: ≥ 3:1 على التعبئة.
        expect(contrastRatio(st.border, st.fill), greaterThanOrEqualTo(3.0),
            reason: '$s/$b الإطار على التعبئة');
        fills.add(st.fill);
      }
      expect(fills.length, _statuses.length, reason: 'تعبئتان متطابقتان في $b');
    }
  });

  for (final b in Brightness.values) {
    testWidgets('تدقيقُ التباين الفعليّ لكلّ الحالات في $b', (tester) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(auditApp(brightness: b, home: _board()));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      final v = auditContrast(tester);
      expect(v, isEmpty, reason: describeViolations(v));
    });
  }

  testWidgets('البطاقةُ تعرض الاسم والحالة والمدّة والإجمالي والضيوف',
      (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(auditApp(brightness: Brightness.light, home: _board()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('T2'), findsOneWidget);
    expect(find.byKey(const Key('table_card_elapsed_2')), findsOneWidget);
    expect(find.byKey(const Key('table_card_total_2')), findsOneWidget);
    expect(find.byKey(const Key('table_card_guests_2')), findsOneWidget);
    // طاولةٌ متاحةٌ: لا مدّةَ ولا إجمالي.
    expect(find.byKey(const Key('table_card_total_1')), findsNothing);
    expect(find.byKey(const Key('table_card_elapsed_1')), findsNothing);
  });

  testWidgets('الاختيارُ ظاهرٌ بعلامةٍ وإطارٍ أسمك', (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        auditApp(brightness: Brightness.dark, home: _board(selectedId: 2)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(TableCard.selectedMarkKey(2)), findsOneWidget);
    expect(find.byKey(TableCard.selectedMarkKey(1)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('صفُّ الدلالة: عدّادٌ لكلّ حالة (حتى الصفر) + الكل', (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    String? picked = 'none';
    await tester.pumpWidget(auditApp(
      brightness: Brightness.light,
      home: Scaffold(
        body: TablesLegendRow(
          counts: countByStatus([
            TableStatus.available,
            TableStatus.available,
            TableStatus.occupied,
          ]),
          selected: null,
          onSelect: (s) => picked = s,
        ),
      ),
    ));
    String countIn(String status) => tester
        .widgetList<Text>(find.descendant(
            of: find.byKey(TablesLegendRow.chipKey(status)),
            matching: find.byType(Text)))
        .last
        .data!;
    expect(countIn(TableStatus.available), '2');
    expect(countIn(TableStatus.occupied), '1');
    expect(countIn(TableStatus.reserved), '0');
    expect(countIn(TablesLegendRow.allKey), '3');
    // حجمُ اللمس ≥ 48.
    expect(tester.getSize(find.byKey(TablesLegendRow.chipKey('available'))).height,
        greaterThanOrEqualTo(48));
    await tester.tap(find.byKey(TablesLegendRow.chipKey(TableStatus.paid)));
    expect(picked, TableStatus.paid);
    final v = auditContrast(tester);
    expect(v, isEmpty, reason: describeViolations(v));
  });

  for (final size in const [Size(1024, 768), Size(1366, 768), Size(1920, 1080)]) {
    testWidgets('بلا فيضان عند ${size.width.toInt()} (RTL)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(auditApp(
          brightness: Brightness.light, home: _board(selectedId: 2)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      // RTL: شريحةُ «الكل» (الأولى) على يمين شريحة «متاحة».
      final all = tester.getTopRight(find.byKey(TablesLegendRow.chipKey('all')));
      final avail =
          tester.getTopRight(find.byKey(TablesLegendRow.chipKey('available')));
      expect(all.dx, greaterThan(avail.dx));
    });
  }
}
