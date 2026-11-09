import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_style_controls.dart';

void main() {
  testWidgets(
    'box property controls deliver fill border width and radius edits',
    (tester) async {
      var box = const ElementBoxStyle();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ElementBoxControls(
                style: box,
                onChanged: (next) => setState(() => box = next),
              ),
            ),
          ),
        ),
      );
      for (final entry in {
        'box-fill': '#123456',
        'box-border': '#654321',
        'box-width': '2',
        'box-radius': '3',
      }.entries) {
        await tester.enterText(find.byKey(ValueKey(entry.key)), entry.value);
        await tester.pump();
      }
      expect(box.fillHex, '#123456');
      expect(box.borderHex, '#654321');
      expect(box.borderWidth, 2);
      expect(box.radiusMm, 3);
      await tester.enterText(
        find.byKey(const ValueKey('box-width')),
        'not a number',
      );
      expect(box.borderWidth, 2);
    },
  );

  testWidgets(
    'table controls edit header zebra rule and dash without changing column order',
    (tester) async {
      var table = const TableSpec(
        columns: [TableColumn(key: 'name', labelAr: 'الصنف')],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => TableStyleControls(
                table: table,
                onChanged: (next) => setState(() => table = next),
              ),
            ),
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('table-header-text')),
        '#FFFFFF',
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('table-zebra')),
        '#EEEEEE',
      );
      await tester.pump();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('table-line-dash')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('متقطع').last);
      await tester.pumpAndSettle();
      expect(table.headerTextHex, '#FFFFFF');
      expect(table.alternateRowHex, '#EEEEEE');
      expect(table.headerBottomRule, isTrue);
      expect(table.lineDash, 'dashed');
      expect(table.columns.map((c) => c.key), ['name']);
    },
  );
}
