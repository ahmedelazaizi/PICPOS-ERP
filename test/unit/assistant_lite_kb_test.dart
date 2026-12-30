// المساعدُ في «لايت» لا يشرح المحاسبة ولا يفتح شاشاتها؛ و«الكاملة» بكل بطاقاتها.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/services/assistant/assistant_kb_engine.dart';

import '../helpers/lite_accounting_terms.dart';

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);
  final text = File('assets/assistant/kb.json').readAsStringSync();
  final all = KbIndex.parse(text);
  final lite = KbIndex.parse(liteKbText(text));

  test('لايت: لا بطاقةَ محاسبة ولا زرَّ إلى شاشتها', () {
    for (final c in lite.cards) {
      // أسماءُ الأدوار الجاهزة، ومنها دورُ «محاسب»: وظيفةٌ لا شاشة.
      if (c.id != 'concept.ready_roles') {
        expect(accountingTerms.hasMatch(c.title), isFalse,
            reason: '${c.id}: ${c.title}');
      }
      expect(kAccountingKbScreens, isNot(contains(c.screenRef)), reason: c.id);
      expect(kAccountingKbScreens, isNot(contains(c.action?.screenRef)),
          reason: c.id);
    }
  });

  test('لايت: بطاقاتُ المتجر والمطعم والخزينة باقية', () {
    for (final screen in const [
      'pos', 'salesInvoices', 'purchases', 'products', 'inventory', //
      'treasury', 'shiftClose', 'customers', 'suppliers', 'reports', 'tables',
    ]) {
      expect(lite.screenIds, contains(screen));
    }
    for (final id in const [
      'proc.open_close_shift', 'proc.treasury_transfer', 'screen.tax_reports', //
      'screen.profit_reports', 'msg.credit_limit_exceeded',
    ]) {
      expect(lite.byId(id), isNotNull, reason: id);
    }
  });

  test('الإصدارُ يختار الفهرس، وداخل الـisolate أيضاً', () async {
    for (final (edition, count) in [
      ('lite', lite.count),
      ('full', all.count),
    ]) {
      EffectiveEdition.debugOverride = edition;
      expect(buildKbEngine(text).index.count, count);
      expect((await buildKbEngineInIsolate(text)).index.count, count);
    }
    expect(lite.count, lessThan(all.count));
  });
}