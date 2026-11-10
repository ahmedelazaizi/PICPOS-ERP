import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/condition_evaluator.dart';
import 'package:picpos_erp/domain/printing/inline_print_tokens.dart';
import 'package:picpos_erp/domain/printing/party_statement_snapshot.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_outline_panel.dart';

import '../../tool/ready_templates/generate.dart';

void main() {
  // Every generated design: the sales set and the revision-3 documents.
  final expected = generatedAllTemplates();
  final catalogue = {
    for (final group in editorFieldGroups)
      for (final field in group.items) field.key,
    // الرمز المرافق لـ page_number يضعه المحرّك لكل صفحة.
    'page_count',
  };

  final payload = PrintPayload(
    invoiceNumber: 'INV-1',
    date: DateTime(2026, 11, 8),
    companyName: '',
    companyAddress: '',
    companyPhone: '',
    subtotal: 0,
    discount: 0,
    tax: 0,
    deliveryFee: 0,
    total: 0,
    paid: 0,
    remaining: 0,
  );

  // Statement tokens resolve against a snapshot (the caller's statement path),
  // one per role: the overdue and outstanding-papers fields exist for one each.
  final statements = [
    for (final supplier in [false, true])
      PartyStatementSnapshot(
        partyName: '',
        partyCode: '',
        isSupplier: supplier,
        periodFrom: DateTime(2026, 10, 1),
        periodTo: DateTime(2026, 10, 31),
        openingBalance: 0,
        closingBalance: 0,
        totalDebit: 0,
        totalCredit: 0,
      ),
  ];

  for (final path in expected.keys) {
    test('$path: printable geometry, typography and catalogue', () {
      final template = jsonDecode(File(path).readAsStringSync()) as Map;
      final paperWidth = template['paperWidth'] as num;
      final thermal = paperWidth <= 80;
      // Printable width per paper: A4 190, A5 134 (148 − 2×7), 80 mm 68 and
      // 58 mm 46 (engine page = roll − 8 mm).
      final printable = _printable[paperWidth]!;
      final heights = jsonDecode(template['bandHeights'] as String) as Map;
      final margins = jsonDecode(template['margins'] as String) as Map;
      final engineWidth = paperWidth - (thermal ? 8 : 0);
      expect(engineWidth - margins['left'] - margins['right'], printable);
      if (!thermal) {
        expect(
          heights.values.cast<num>().fold<num>(0, (sum, h) => sum + h),
          lessThanOrEqualTo(
            (template['paperHeight'] as num) -
                margins['top'] -
                margins['bottom'],
          ),
        );
      }
      final elements = (template['elements'] as List).cast<Map>();
      final orders = elements.map((e) => e['sortOrder']).toList();
      expect(orders.toSet().length, orders.length);
      expect(template['layoutVersion'], 2);
      for (final element in elements) {
        expect(element['xMm'], greaterThanOrEqualTo(0));
        expect(element['yMm'], greaterThanOrEqualTo(0));
        expect(element['wMm'], greaterThan(0));
        expect(element['hMm'], greaterThan(0));
        expect(
          element['xMm'] + element['wMm'],
          lessThanOrEqualTo(printable + 0.001),
        );
        expect(
          element['yMm'] + element['hMm'],
          lessThanOrEqualTo((heights[element['bandId']] as num) + 0.001),
        );
        expect(element['fontSize'], greaterThanOrEqualTo(8));
        expect(element['textAlign'], isIn(['start', 'center', 'end']));
        if (element['condition'] != null) {
          expect(conditionField(element['condition'] as String), isNotNull);
        }
        final tokens = <String>{
          if (element['type'] == 'variable' ||
              element['type'] == 'image' ||
              element['type'] == 'qr_code')
            element['content'] as String,
          if (conditionField(element['condition'] as String?)
              case final String field)
            field,
          for (final match in inlinePrintTokenPattern.allMatches(
            element['content'] as String,
          ))
            match[1]!,
        };
        expect(
          tokens
              .difference(catalogue)
              .where(
                (token) =>
                    resolveKnownContentValue(token, payload) == null &&
                    statements.every(
                      (s) => resolvePartyStatementValue(token, s) == null,
                    ),
              ),
          isEmpty,
          reason: '$element',
        );
      }
      // Empty-block flags: a tied element (frame, label, title) needs a group
      // that has at least one value element in its band, or it would never
      // print; and a meta label without a condition prints orphaned.
      Map styleOf(Map e) =>
          jsonDecode((e['extraStyles'] as String?) ?? '{}') as Map;
      for (final element in elements) {
        final style = styleOf(element);
        if (style['hideWhenEmpty'] != true) continue;
        final group = style['group'];
        expect(group, isA<String>(), reason: 'hideWhenEmpty needs a group');
        expect(
          elements.where(
            (other) =>
                other['bandId'] == element['bandId'] &&
                styleOf(other)['group'] == group &&
                styleOf(other)['hideWhenEmpty'] != true,
          ),
          isNotEmpty,
          reason: 'no value element in group $group of ${element['bandId']}',
        );
      }
      if (template['templateCategory'] != 'party_statement') {
        for (final element in elements.where(
          (e) =>
              e['bandId'] == 'info' &&
              e['type'] == 'text' &&
              !(e['content'] as String).contains('{'),
        )) {
          expect(
            element['condition'],
            isNotNull,
            reason: 'meta label without a condition: $element',
          );
        }
      }
      for (var i = 0; i < elements.length; i++) {
        for (var j = i + 1; j < elements.length; j++) {
          final a = elements[i];
          final b = elements[j];
          if (a['bandId'] != b['bandId'] ||
              exclusive(a, b) ||
              underlays(a, b) ||
              underlays(b, a))
            continue;
          expect(overlaps(a, b), isFalse, reason: 'overlap: $a / $b');
        }
      }
      final settings = template['tableSettings'] as Map;
      final columns = (settings['columns'] as List).cast<Map>();
      expect(
        columns.fold<double>(0, (sum, c) => sum + (c['flex'] as num)),
        printable,
      );
      expect(
        columns.every(
          (c) =>
              (c['labelAr'] as String).isNotEmpty &&
              (c['labelEn'] as String).isNotEmpty,
        ),
        isTrue,
      );
      final style = settings['style'] as Map;
      expect(style['fontSize'], greaterThanOrEqualTo(8));
      expect(settings['headerFontSize'], greaterThanOrEqualTo(8));
      expect(style['autoRowHeight'], isTrue);
      if (thermal) expect(style['headerBackgroundHex'], isNull);
      if (paperWidth == 58) {
        // 58 mm: stacked rows (name / qty × price / total) on the four
        // columns the stacked row can show, 8 pt body.
        expect(style['itemLayout'], 'stacked');
        expect(columns.map((c) => c['key']), [
          'name',
          'quantity',
          'price',
          'total',
        ]);
        expect(style['fontSize'], greaterThanOrEqualTo(8));
      }
    });
  }
}

const _printable = <num, double>{210: 190.0, 148: 134.0, 80: 68.0, 58: 46.0};

// الخلفية تحيط محتواها عمداً؛ تداخل صناديق النصوص يظل ممنوعاً.
bool underlays(Map background, Map foreground) =>
    background['type'] == 'rect' &&
    background['xMm'] <= foreground['xMm'] + 0.001 &&
    background['yMm'] <= foreground['yMm'] + 0.001 &&
    background['xMm'] + background['wMm'] >=
        foreground['xMm'] + foreground['wMm'] - 0.001 &&
    background['yMm'] + background['hMm'] >=
        foreground['yMm'] + foreground['hMm'] - 0.001;

bool overlaps(Map a, Map b) =>
    a['xMm'] < b['xMm'] + b['wMm'] - 0.001 &&
    b['xMm'] < a['xMm'] + a['wMm'] - 0.001 &&
    a['yMm'] < b['yMm'] + b['hMm'] - 0.001 &&
    b['yMm'] < a['yMm'] + a['hMm'] - 0.001;

bool exclusive(Map a, Map b) {
  final first = a['condition'] as String?;
  final second = b['condition'] as String?;
  if (first == null || second == null) return false;
  if (conditionField(first) == conditionField(second) &&
      first.contains(' == ') &&
      second.contains(' == ') &&
      first != second) {
    return true;
  }
  return (first.contains(' == ') &&
          first.replaceFirst(' == ', ' != ') == second) ||
      (first.contains(' != ') && first.replaceFirst(' != ', ' == ') == second);
}
