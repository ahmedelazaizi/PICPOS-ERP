// CON-Z: طفراتٌ بتطابق SHA-256 على حارسَين:
//  ١) حجبُ «لايت» للتقارير: إزالةُ `tx_einvoice` من المجموعة ⇒ يفشل الكاشف؛
//  ٢) القائمةُ العامةُ للأجهزة: إظهارُ جهاز pos فيها ⇒ يفشل الكاشف.
// لكلٍّ: نصُّ الحراسة الحاليّ يطابق SHA-256 المثبَّتَ (فأيُّ تعديلٍ صامتٍ يُسقط
// الاختبارَ)، والطفرةُ في الذاكرة تغيّر SHA-256 للملف وتُسقط الكاشف، ولا يُكتب
// شيءٌ على القرص. السلوكُ نفسُه مُختبَرٌ في `reports_lite_catalog_test.dart` و
// `linked_devices_single_owner_test.dart`.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

String _lf(String s) => s.replaceAll('\r\n', '\n');
String _sha(String s) => sha256.convert(utf8.encode(s)).toString();

const _filter =
    'lib/presentation/reports_picpos/screens/reports_picpos_edition_filter.dart';
const _devices =
    'lib/presentation/settings_picpos/screens/linked_devices_section.dart';

class _Guard {
  const _Guard(this.name, this.path, this.pattern, this.mutate, this.detect,
      this.pinnedSha);

  final String name;
  final String path;
  final String pattern;

  /// الطفرة: ما يحلّ محلّ نصّ الحراسة.
  final String Function(String guardText) mutate;

  /// الكاشف على **مصدر الملف كاملاً**: صحيحٌ ما دامت الحراسةُ قائمة.
  final bool Function(String source) detect;
  final String pinnedSha;
}

final _guards = <_Guard>[
  _Guard(
    'حجب tx_einvoice في «لايت»',
    _filter,
    r'const Set<String> kLiteHiddenReportEntryIds = <String>\{[^}]*\};',
    (g) => g.replaceFirst("  'tx_einvoice',\n", ''),
    (src) {
      final block = RegExp(
              r'const Set<String> kLiteHiddenReportEntryIds = <String>\{([^}]*)\};')
          .firstMatch(src)
          ?.group(1);
      return block != null && block.contains("'tx_einvoice'");
    },
    '3891415459ba0ff91ea402f0fbe0dff7fed2af73a30214b78e69412521287285',
  ),
  _Guard(
    'القائمة العامة تستثني نوعَ pos والمخازن',
    _devices,
    r'if \(d\.isPaired && !_kindsWithOwnCard\.contains\(d\.deviceKind\)\) d,',
    (g) => 'if (d.isPaired) d,',
    (src) => src.contains('!_kindsWithOwnCard.contains(d.deviceKind)'),
    '9a76f8e5bc9c07866bddaf6f9987437ba78c5215cd03595970299552dbd5f2bf',
  ),
  _Guard(
    'نوعُ pos في أنواع البطاقات المستقلّة',
    _devices,
    r"const _kindsWithOwnCard = <String>\{'pos', 'warehouse'\};",
    (g) => "const _kindsWithOwnCard = <String>{'warehouse'};",
    (src) {
      final m = RegExp(r'const _kindsWithOwnCard = <String>\{([^}]*)\};')
          .firstMatch(src);
      return m != null && m.group(1)!.contains("'pos'");
    },
    '4373ccf83b00332ec2ac5298c2a6be07565422adaf749b52a853b7f33abc3c4d',
  ),
];

void main() {
  final before = <String, String>{};

  setUpAll(() {
    for (final g in _guards) {
      before[g.path] = _sha(File(g.path).readAsStringSync());
    }
  });

  for (final g in _guards) {
    test('حراسة: ${g.name}', () {
      final src = _lf(File(g.path).readAsStringSync());
      final re = RegExp(g.pattern);
      final m = re.firstMatch(src);
      expect(m, isNotNull, reason: 'الحراسة غير موجودة في ${g.path}');
      expect(_sha(m!.group(0)!), g.pinnedSha,
          reason: 'نصُّ الحراسة تغيّر (${g.name}): ${_sha(m.group(0)!)}');
      expect(g.detect(src), isTrue, reason: 'الكاشف لا يرى الحراسةَ القائمة');

      // الطفرة في الذاكرة.
      final mutated = src.replaceFirst(re, g.mutate(m.group(0)!));
      expect(_sha(mutated), isNot(_sha(src)), reason: 'الطفرة لم تغيّر الملف');
      expect(g.detect(mutated), isFalse,
          reason: 'الكاشف لم يلحظ الطفرة (${g.name})');
    });
  }

  test('لا ملفَّ كُتب أثناء الطفرات (SHA-256 قبلَ == بعد)', () {
    for (final g in _guards) {
      expect(_sha(File(g.path).readAsStringSync()), before[g.path],
          reason: g.path);
    }
  });
}
