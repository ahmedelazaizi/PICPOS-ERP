import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/summary_card.dart';

/// Widget tests for reusable components
void main() {
  group('SummaryCard Data', () {
    test('SummaryCard has required properties', () {
      const card = SummaryCard(
        title: 'Test',
        value: '100',
        icon: Icons.star,
        color: Colors.blue,
      );
      
      expect(card.title, equals('Test'));
      expect(card.value, equals('100'));
      expect(card.expanded, isTrue); // default
    });

    test('SummaryCardCompact has required properties', () {
      const card = SummaryCardCompact(
        title: 'Compact',
        value: '50',
        icon: Icons.star,
        color: Colors.red,
      );
      
      expect(card.title, equals('Compact'));
      expect(card.value, equals('50'));
    });
  });
}
