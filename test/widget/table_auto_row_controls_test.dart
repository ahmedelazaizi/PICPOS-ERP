import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_properties_panel.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_style_controls.dart';

const _columns = [
  TableColumn(key: 'name', labelAr: 'الصنف'),
  TableColumn(key: 'total', labelAr: 'الإجمالي'),
];

void main() {
  testWidgets('auto row height and item layout controls edit the table spec', (
    tester,
  ) async {
    var table = const TableSpec(columns: _columns);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => TableRowLayoutControls(
                table: table,
                onChanged: (next) => setState(() => table = next),
              ),
            ),
          ),
        ),
      ),
    );

    // Arabic labels are on screen; defaults are off / columns.
    expect(find.text('ارتفاع الصف تلقائي'), findsOneWidget);
    expect(find.text('شكل سطر الصنف'), findsOneWidget);
    expect(table.autoRowHeight, isFalse);
    expect(table.itemLayout, kItemLayoutTable);

    await tester.tap(find.byKey(const ValueKey('table-auto-row-height')));
    await tester.pump();
    expect(table.autoRowHeight, isTrue);

    await tester.tap(find.byKey(const ValueKey('table-item-layout')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مكدّس (سطران)').last);
    await tester.pumpAndSettle();
    expect(table.itemLayout, kItemLayoutStacked);
    expect(table.autoRowHeight, isTrue, reason: 'other fields untouched');

    await tester.tap(find.byKey(const ValueKey('table-auto-row-height')));
    await tester.pump();
    expect(table.autoRowHeight, isFalse);
    expect(table.itemLayout, kItemLayoutStacked);
  });

  testWidgets('the table properties panel exposes both controls', (
    tester,
  ) async {
    TableSpec? edited;
    const table = TableSpec(columns: _columns);
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorPropertiesPanel(
            document: TemplateDocument(
              paper: const PaperSpec(
                widthMm: 210,
                heightMm: 297,
                margins: MarginsMm.all(10),
              ),
              bands: const [],
              table: table,
            ),
            element: null,
            band: null,
            showTable: true,
            onEditElement:
                ({
                  labelAr,
                  labelEn,
                  fontSize,
                  bold,
                  visible,
                  align,
                  colorHex,
                  condition,
                }) {},
            onMoveElement: (_, _) {},
            onResizeElement: (_, _) {},
            onRemoveElement: () {},
            onEditBand: ({heightMm, repeatEachPage, autoHeight, visible}) {},
            onToggleColumn: (_) {},
            onMoveColumn: (_, _) {},
            onEditColumn: (_, {labelAr, labelEn, flex, decimals}) {},
            onEditTable:
                ({
                  fontSize,
                  headerFontSize,
                  bilingualHeaders,
                  repeatHeader,
                  keepRowTogether,
                  outerBorder,
                  horizontalLines,
                  verticalLines,
                  rowHeightMm,
                  lineWidth,
                  lineColorHex,
                  headerBackgroundHex,
                  cellPaddingMm,
                }) {},
            onEditTableStyle: (next) => edited = next,
          ),
        ),
      ),
    );

    final checkbox = find.byKey(const ValueKey('table-auto-row-height'));
    await tester.scrollUntilVisible(
      checkbox,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(checkbox);
    await tester.pump();

    expect(edited, isNotNull, reason: 'the panel delivers the edit');
    expect(edited!.autoRowHeight, isTrue);
    expect(find.byKey(const ValueKey('table-item-layout')), findsOneWidget);
  });
}
