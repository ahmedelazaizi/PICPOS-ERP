// مداخلُ شاشات المحاسبة المخفيّة في «لايت»: مركزُ التقارير + الإعدادات + بوابةُ
// الإقلاع. «الكاملة» بلا تغيير.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/edition_features.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';

PicposReportEntry _e(String id) => PicposReportEntry(
    id: id, title: id, subtitle: id, action: () {});

List<PicposReportCategory> _cats() => [
      PicposReportCategory(
        id: 'taxes',
        title: 't',
        icon: Icons.add,
        color: Colors.red,
        mainReports: [_e('tx_main'), _e('tx_vat_recon')],
        shortcuts: [const PicposReportShortcut('tx_sales', 's', 'tx_main')],
      ),
      PicposReportCategory(
        id: 'analytics',
        title: 'a',
        icon: Icons.add,
        color: Colors.red,
        mainReports: [_e('an_sales'), _e('an_financial')],
      ),
    ];

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  test('lite: تُخفى القوائمُ الماليةُ وتسويةُ ض.ق.م وتبقى بقيّةُ التقارير', () {
    EffectiveEdition.debugOverride = 'lite';
    final out = hideLiteReportEntries(_cats());
    final ids = [for (final c in out) for (final e in c.mainReports) e.id];
    expect(ids, ['tx_main', 'an_sales']);
    expect(out.first.shortcuts, hasLength(1));
  });

  test('full: القائمةُ نفسُها بلا تغيير', () {
    EffectiveEdition.debugOverride = 'full';
    final cats = _cats();
    expect(identical(hideLiteReportEntries(cats), cats), isTrue);
  });

  test('المزوِّد الواحد يتبع الإصدار الفعلي', () {
    EffectiveEdition.debugOverride = 'lite';
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(isLiteEditionProvider), isTrue);
    for (final f in EditionFeature.values) {
      expect(editionAllows(f), isFalse, reason: f.name);
    }
    EffectiveEdition.debugOverride = 'full';
    for (final f in EditionFeature.values) {
      expect(editionAllows(f), isTrue, reason: f.name);
    }
  });

  test('مدخلا الإعدادات وبوابةُ الإقلاع محروسان بالمزوِّد (حارسُ مصدر)', () {
    final settings = File(
            'lib/presentation/settings_picpos/screens/settings_picpos_sections_security.dart')
        .readAsStringSync();
    expect(
        settings,
        contains(
            'if (editionAllows(EditionFeature.accountMapping))'));
    final life = File('lib/app_main_screen_lifecycle.dart').readAsStringSync();
    expect(life, contains('editionAllows(EditionFeature.fiscalYears)'));
  });
}