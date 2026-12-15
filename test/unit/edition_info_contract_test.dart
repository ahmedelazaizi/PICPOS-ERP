// عقد الإصدار (LITE-3 د-1): `kLiteBlockedModules` مشتقّةٌ من `_kRules` لا قائمةٌ
// ثانيةٌ تنحرف؛ و`editionInfoJson()` تُرجع الإصدار الفعليَّ والوحدات المحجوبة
// (في «الكاملة» قائمةٌ فارغة). اختبارُ منعِ الانحراف: كلُّ وحدةٍ في قواعد
// البوابة ظاهرةٌ في القائمة، وكلُّ وحدةٍ في جداول `sync/pull` المحجوبة كذلك.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/services/api/edition_route_gate.dart';

const _gatePath = 'lib/services/api/edition_route_gate.dart';

String _src() => File(_gatePath).readAsStringSync().replaceAll('\r', '');

/// وحداتُ `_kRules` كما تُقرأ من نصّ المصدر (القاعدةُ خاصّةٌ بالملف).
Set<String> _rulesModules() {
  final s = _src();
  final start = s.indexOf('const List<_Rule> _kRules');
  final end = s.indexOf('];\n', start);
  expect(start, greaterThan(0));
  expect(end, greaterThan(start));
  return {
    for (final m in RegExp(r'_Rule\(\s*EditionModule\.(\w+)')
        .allMatches(s.substring(start, end)))
      m.group(1)!,
  };
}

/// ثوابتُ `EditionModule` كما في المصدر: اسمُ الثابت ⇒ قيمتُه.
Map<String, String> _moduleConstants() {
  final s = _src();
  return {
    for (final m
        in RegExp(r"static const (\w+) = '(\w+)';").allMatches(s))
      m.group(1)!: m.group(2)!,
  };
}

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  test('كلُّ وحدةٍ في _kRules ظاهرةٌ في kLiteBlockedModules (منعُ الانحراف)', () {
    final consts = _moduleConstants();
    final ruleModules = _rulesModules();
    expect(ruleModules, isNotEmpty);
    for (final name in ruleModules) {
      expect(consts.containsKey(name), isTrue, reason: 'ثابتٌ مجهول $name');
      expect(kLiteBlockedModules, contains(consts[name]),
          reason: 'الوحدة ${consts[name]} في _kRules وغائبةٌ عن القائمة');
    }
    // العكس: لا وحدةَ في القائمة بلا قاعدة (لا قائمةَ ثانية).
    expect(kLiteBlockedModules.toSet(),
        {for (final n in ruleModules) consts[n]!});
  });

  test('القائمةُ مشتقّةٌ من _kRules في المصدر لا حرفيّة', () {
    final s = _src();
    final i = s.indexOf('kLiteBlockedModules =');
    expect(i, greaterThan(0));
    final decl = s.substring(i, s.indexOf(';', i));
    expect(decl, contains('_kRules'));
    expect(decl, isNot(contains("'")), reason: 'لا نصوصَ حرفيّةً في القائمة');
  });

  test('كلُّ وحدةٍ في kLiteBlockedSyncTables ضمن القائمة', () {
    for (final e in kLiteBlockedSyncTables.entries) {
      expect(kLiteBlockedModules, contains(e.value),
          reason: 'جدول ${e.key} يخصّ ${e.value} وهي غائبة');
    }
  });

  test('كلُّ وحدةٍ يحجبها liteBlockedModule لمسارٍ ما ضمن القائمة', () {
    const probes = [
      ('POST', '/api/accounts'),
      ('GET', '/api/accounting/x'),
      ('GET', '/api/vouchers'),
      ('GET', '/api/fixed-assets'),
      ('GET', '/api/op-expenses'),
      ('GET', '/api/hr'),
      ('GET', '/api/payroll'),
      ('GET', '/api/einvoice'),
    ];
    for (final (m, p) in probes) {
      final mod = liteBlockedModule(m, p);
      expect(mod, isNotNull, reason: '$m $p');
      expect(kLiteBlockedModules, contains(mod));
    }
  });

  test('lite ⇒ أربعُ وحدات بالأسماء المرجعيّة', () {
    expect(kLiteBlockedModules.toSet(),
        {'accounting', 'fixed_assets', 'hr', 'einvoice'});
    expect(kLiteBlockedModules, hasLength(4), reason: 'بلا تكرار');
    // التصنيعُ وعروضُ الأسعار غيرُ محجوبَين (LITE-2a).
    expect(kLiteBlockedModules, isNot(contains('manufacturing')));
    expect(kLiteBlockedModules, isNot(contains('quotations')));
  });

  test('editionInfoJson في lite: الإصدارُ والقائمةُ كاملةً', () {
    EffectiveEdition.debugOverride = 'lite';
    final j = editionInfoJson();
    expect(j['edition_effective'], 'lite');
    expect(j['edition_blocked_modules'], kLiteBlockedModules);
    expect(jsonDecode(jsonEncode(j)), {
      'edition_effective': 'lite',
      'edition_blocked_modules': kLiteBlockedModules,
    });
  });

  test('editionInfoJson في full: قائمةٌ فارغة', () {
    EffectiveEdition.debugOverride = 'full';
    final j = editionInfoJson();
    expect(j['edition_effective'], 'full');
    expect(j['edition_blocked_modules'], isEmpty);
  });

  test('القائمةُ المرجَعةُ في lite لا تُعدَّل من الخارج', () {
    EffectiveEdition.debugOverride = 'lite';
    final list = editionInfoJson()['edition_blocked_modules'] as List;
    expect(() => list.add('x'), throwsUnsupportedError);
    expect(kLiteBlockedModules, isNot(contains('x')));
  });
}