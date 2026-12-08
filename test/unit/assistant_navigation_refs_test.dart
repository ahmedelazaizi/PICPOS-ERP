// المساعد الذكي (د-5) — التنقّل: كلُّ `screenRef` في kb.json الفعليّ اسمُ
// `ScreenId` صالح، و«افتح الشاشة» لا ترمي وتُرسل الفهرسَ الصحيح، وحراسةُ الظهور
// تمنع ما لا يملكه المستخدم.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_shell_host.dart';

Set<String> _refs() {
  final j = jsonDecode(File('assets/assistant/kb.json').readAsStringSync())
      as Map<String, dynamic>;
  return {
    for (final c in j['cards'] as List)
      if ((c as Map)['screenRef'] != null) c['screenRef'] as String,
  };
}

void main() {
  final refs = _refs();

  test('الأصلُ يحوي 86 مرجعَ شاشةٍ مميَّزاً', () {
    expect(refs.length, 86);
  });

  test('🔴 كلُّ screenRef في kb.json اسمُ ScreenId صالح ويفتح بلا رمي', () {
    final unknown = <String>[];
    for (final r in refs) {
      final nav = <int>[];
      Object? thrown;
      var opened = false;
      try {
        opened = openAssistantScreenRef(r, nav.add);
      } catch (e) {
        thrown = e;
      }
      expect(thrown, isNull, reason: r);
      if (!opened) unknown.add(r);
      final id = assistantScreenIdFor(r);
      if (id != null) {
        expect(id.name, r);
        expect(nav, [id.navigationIndex], reason: r);
      }
    }
    expect(unknown, isEmpty, reason: 'مراجعُ لا تطابق ScreenId: $unknown');
  });

  test('🔴 غيرُ المسموح لا يُفتح (حراسةُ الظهور) ولا يرمي', () {
    final nav = <int>[];
    const id = ScreenId.fiscalYear;
    expect(
        openAssistantScreenRef('fiscalYear', nav.add,
            isAllowed: (i) => i != id.navigationIndex),
        isFalse);
    expect(nav, isEmpty);
    expect(
        openAssistantScreenRef('fiscalYear', nav.add,
            isAllowed: (i) => i == id.navigationIndex),
        isTrue);
    expect(nav, [id.navigationIndex]);
  });

  test('معرّفٌ مجهول ⇒ false بلا تنقّل ولا رمي', () {
    final nav = <int>[];
    expect(openAssistantScreenRef('لا_شاشة', nav.add), isFalse);
    expect(assistantScreenIdFor(''), isNull);
    expect(nav, isEmpty);
  });
}
