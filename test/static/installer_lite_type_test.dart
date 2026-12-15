// LITE-3c (d-6): حارس ثابت لنوع التثبيت الافتراضي في installer/setup_picpos.iss.
//
// النوع الافتراضي (الأول في [Types]) يثبّت التطبيق وحده على SQLite، بلا مكوّن
// PostgreSQL؛ وPostgreSQL اختياري صريح لا يظهر إلا في النوع المخصّص المنفصل.
// ولا يتغيّر معه: AppId، واسم ملف المثبّت، ونسخ القاعدة قبل الترقية.
//
// Inno لا يُبنى هنا: الاختبار يقرأ نصّ السكربت فقط.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// أسطر قسم `[name]` بلا تعليقات (`;`) ولا أسطر فارغة.
List<String> _section(String iss, String name) {
  final lines = iss.replaceAll('\r\n', '\n').split('\n');
  final out = <String>[];
  var inside = false;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.startsWith('[') && line.endsWith(']')) {
      inside = line == '[$name]';
      continue;
    }
    if (inside && line.isNotEmpty && !line.startsWith(';')) out.add(line);
  }
  return out;
}

String _param(String line, String key) {
  final m = RegExp('$key:\\s*("([^"]*)"|[^;]*)').firstMatch(line);
  if (m == null) return '';
  return (m.group(2) ?? m.group(1) ?? '').trim();
}

Set<String> _typesOf(String componentLine) => _param(componentLine, 'Types')
    .split(RegExp(r'\s+'))
    .where((e) => e.isNotEmpty)
    .toSet();

void main() {
  late String iss;
  late List<String> types;
  late List<String> components;

  setUpAll(() {
    iss = File('installer/setup_picpos.iss').readAsStringSync();
    types = _section(iss, 'Types');
    components = _section(iss, 'Components');
  });

  group('نوع التثبيت الافتراضي بلا PostgreSQL', () {
    test('الأقسام قُرئت فعلاً (وإلا صار الحكم فارغاً)', () {
      expect(types, isNotEmpty, reason: 'لا قسم [Types] في setup_picpos.iss');
      expect(components.any((l) => _param(l, 'Name') == 'app'), isTrue);
      expect(components.any((l) => _param(l, 'Name') == 'pgsql'), isTrue,
          reason: 'مكوّن pgsql يجب أن يبقى متاحاً اختيارياً');
    });

    test('النوع الافتراضي (الأول) ليس المخصّص، وله مخصّص منفصل', () {
      final first = types.first;
      expect(_param(first, 'Flags'), isNot(contains('iscustom')),
          reason: 'أول نوع هو الافتراضي ويجب ألا يكون النوع المخصّص');
      expect(types.any((l) => _param(l, 'Flags').contains('iscustom')), isTrue,
          reason: 'يلزم نوع مخصّص منفصل يتيح اختيار PostgreSQL');
    });

    test('🔴 مكوّن pgsql ليس في النوع الافتراضي ولا في أي نوع غير مخصّص', () {
      final defaultType = _param(types.first, 'Name');
      final customNames = {
        for (final l in types)
          if (_param(l, 'Flags').contains('iscustom')) _param(l, 'Name'),
      };
      final pg = components.firstWhere((l) => _param(l, 'Name') == 'pgsql');
      final pgTypes = _typesOf(pg);
      expect(pgTypes, isNotEmpty);
      expect(pgTypes, isNot(contains(defaultType)),
          reason: 'PostgreSQL ضمن النوع الافتراضي «$defaultType»: '
              'عميل لايت (SQLite) لا يُثبَّت له PostgreSQL افتراضياً.');
      expect(pgTypes.difference(customNames), isEmpty,
          reason: 'pgsql يُسمح له بالنوع المخصّص وحده، وجد: $pgTypes');
      // أسماء Inno المضمَّنة: لو عادت لا تعيد PostgreSQL إلى نوع جاهز.
      expect(pgTypes, isNot(contains('full')));
      expect(pgTypes, isNot(contains('compact')));
    });

    test('النوع الافتراضي يثبّت التطبيق (app)', () {
      final defaultType = _param(types.first, 'Name');
      final app = components.firstWhere((l) => _param(l, 'Name') == 'app');
      expect(_typesOf(app), contains(defaultType));
    });

    test('تنزيل PostgreSQL وتثبيته مشروطان باختيار المكوّن صراحةً', () {
      expect(iss, contains("NeedPG := WizardIsComponentSelected('pgsql');"));
      expect(iss, contains('if NeedPG then'));
    });
  });

  group('ما يجب ألا يتغيّر', () {
    test('AppId كما هو (تغييره يُخفي كل تثبيت قائم عن مسار الترقية)', () {
      expect(iss,
          contains('#define AppId        "{{6700CCE0-EF37-4843-A057-F7799252DAA9}"'));
      expect(_section(iss, 'Setup'), contains('AppId={#AppId}'));
    });

    test('اسم ملف المثبّت وملف الإصدار كما هما', () {
      final setup = _section(iss, 'Setup');
      expect(setup,
          contains('OutputBaseFilename={#ShortName}-Setup-{#AppVersion}'));
      expect(setup, contains('AppVersion={#AppVersion}'));
      expect(iss, contains('#define ShortName    "PicPos"'));
      expect(RegExp(r'#define\s+AppVersion\s+"\d+\.\d+\.\d+\.\d+"').hasMatch(iss),
          isTrue);
    });

    test('الترقية ما زالت تنسخ القاعدة قبل أي تغيير', () {
      expect(iss, contains('#include "preupgrade_backup.isi"'));
      // PrepareToInstall ينفّذ النسخ ويُرجع نتيجته (إخفاقه يوقف التثبيت).
      final prepare = RegExp(
              r'function PrepareToInstall\(var NeedsRestart: Boolean\): String;\s*begin\s*Result := PreUpgradeBackup\(\);\s*end;')
          .hasMatch(iss.replaceAll('\r\n', '\n'));
      expect(prepare, isTrue,
          reason: 'PrepareToInstall يجب أن يستدعي PreUpgradeBackup() ويعيد نتيجته');

      final isi = File('installer/preupgrade_backup.isi').readAsStringSync();
      expect(isi, contains('function PreUpgradeBackup'));
      expect(isi, contains('FileCopy(Src, Dst, False)'));
      expect(isi, contains('picpos_*.db'));
      expect(isi, contains('_preupgrade_'));
    });
  });
}
