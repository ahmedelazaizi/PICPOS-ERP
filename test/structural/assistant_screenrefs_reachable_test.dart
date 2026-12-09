// المساعد الذكي — التوجيه العميق (الدفعة أ): كلُّ `screenRef` في kb.json يبلغه
// مديرُ النظام فعلاً في باقة `unified`.
//
// السببُ: زرُّ «افتح الشاشة» كان يُرفض حتى لمدير النظام لأنّ نطاقَ الباقة يسبق
// الصلاحيةَ (`screen_access_selectors.dart`)، و`ScreenRegistry.forProfile`
// يستبدل `parties`/`hr`/`distribution` ويُسقط `stockRequisitions`/`cycleCounting`
// وغيرَها. فبطاقةٌ مرجعُها شاشةٌ لا تبلغها أيُّ باقةٍ زرُّها ميّت.
//
// يستعمل الكودَ الفعليَّ `ScreenRegistry` (لا محاكاةً نصّية تتقادم)، ويثبّت أنّ
// المسحَ النصّيَّ في المولِّد (`picposUnreachableScreens`) يطابقه.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';

import '../../tool/gen_assistant_kb.dart';

/// كل `screenRef` في kb.json: مرجع البطاقة ومرجع `action` (التوجيه العميق).
Set<String> _refs(String kbText) {
  final j = jsonDecode(kbText) as Map<String, dynamic>;
  return {
    for (final c in j['cards'] as List) ...[
      if ((c as Map)['screenRef'] != null) c['screenRef'] as String,
      if (c['action'] != null) (c['action'] as Map)['screenRef'] as String,
    ],
  };
}

Set<String> _reachable(BusinessProfile p) =>
    {for (final s in ScreenRegistry.forProfile(p)) s.name};

/// المراجعُ التي لا تبلغها [profile]: اسمٌ غيرُ صالح أو خارجَ نطاق الباقة.
Set<String> _dead(Set<String> refs, BusinessProfile profile) {
  final names = {for (final s in ScreenId.values) s.name};
  final reach = _reachable(profile);
  return {
    for (final r in refs)
      if (!names.contains(r) || !reach.contains(r)) r,
  };
}

void main() {
  final kbText = File('assets/assistant/kb.json').readAsStringSync();
  final refs = _refs(kbText);
  final registryText =
      File('lib/core/navigation/screen_registry.dart').readAsStringSync();
  final screenIdText =
      File('lib/core/navigation/screen_id.dart').readAsStringSync();

  test('🔴 (أ) كلُّ screenRef اسمُ ScreenId صالح', () {
    final names = {for (final s in ScreenId.values) s.name};
    expect(refs.where((r) => !names.contains(r)), isEmpty);
  });

  test('🔴 (ب) لا مرجعَ إلى شاشةٍ مستبدَلةٍ أو متقاعدةٍ في PicPos', () {
    final unreachable = picposUnreachableScreens(registryText, screenIdText);
    final hit = refs.intersection(unreachable);
    expect(hit, isEmpty,
        reason: 'مراجعُ لا تبلغها أيُّ باقة PicPos: $hit');
  });

  test('🔴 (ج) عددُ المراجع غير القابلة للوصول في باقة unified = 0', () {
    final dead = _dead(refs, BusinessProfile.unified);
    expect(dead, isEmpty,
        reason: 'زرُّ «افتح الشاشة» يُرفض حتى لمدير النظام لهذه المراجع: $dead');
  });

  test('الكاشفُ يلتقط مرجعاً ميتاً (mutation داخليّ)', () {
    for (final dead in const [
      'parties',
      'hr',
      'distribution',
      'cycleCounting',
      'stockRequisitions',
      'auditDashboard',
      'syncConflicts',
      'لا_شاشة',
    ]) {
      expect(_dead({...refs, dead}, BusinessProfile.unified), {dead},
          reason: dead);
      expect(picposUnreachableScreens(registryText, screenIdText).contains(dead),
          dead == 'لا_شاشة' ? isFalse : isTrue,
          reason: dead);
    }
  });

  test('🔴 المسحُ النصّيُّ في المولِّد = ما لا تبلغه أيُّ باقةٍ في السجلّ الفعليّ',
      () {
    final union = <String>{
      for (final p in BusinessProfile.values) ..._reachable(p),
    };
    final real = {
      for (final s in ScreenId.values)
        if (!union.contains(s.name)) s.name,
    };
    expect(picposUnreachableScreens(registryText, screenIdText), real,
        reason: 'المولِّد (tool/gen_assistant_kb.dart) انحرف عن '
            'ScreenRegistry: حدّث picposUnreachableScreens');
  });

  test('معلومة: القابلُ للوصول من المراجع في كلّ باقة', () {
    final lines = <String>[];
    for (final p in BusinessProfile.values) {
      final reach = _reachable(p);
      final ok = refs.where(reach.contains).length;
      lines.add('${p.name}: $ok/${refs.length}');
    }
    // ignore: avoid_print
    print('screenRef reachable per profile -> ${lines.join(' | ')}');
    expect(refs, isNotEmpty);
  });
}
