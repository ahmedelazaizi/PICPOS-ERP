// يضمن ألا تبقى لقطةٌ ذهبيةٌ يتيمة ولا تنقص لقطة: قائمةُ المشاهد في
// `golden/first_run_goldens_manifest.dart` = ملفاتُ PNG تحت `golden/goldens/`، مع قيد
// الحجم (كلُّ لقطة ≤ 150KB والمجموع ≤ 6MB). لا يعتمد على نظام التشغيل ولا على الخط.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'golden/first_run_goldens_manifest.dart';

void main() {
  final dir = Directory(kGoldenDir);
  final onDisk = dir.existsSync()
      ? (dir
            .listSync()
            .whereType<File>()
            .map((f) => f.uri.pathSegments.last)
            .toList()
          ..sort())
      : <String>[];

  test('أسماءُ اللقطات المتوقعة فريدةٌ وبدقتين معتمدتين فقط', () {
    final expected = expectedGoldenFiles();
    expect(expected.toSet().length, expected.length);
    for (final s in goldenScenes()) {
      for (final w in s.widths) {
        expect(kGoldenResolutions.keys, contains(w), reason: s.id);
      }
    }
    // 21 صفحة (مستقل 7 + مقرّ 8 + فرع 6) × دقتين على الأقل.
    expect(
      goldenScenes().where((s) => !s.dark && s.kind == GoldenKind.page).length,
      21,
    );
  });

  test('عددُ ملفات PNG الموجودة = عددُ اللقطات المتوقعة، بلا يتيمٍ ولا ناقص', () {
    final expected = (expectedGoldenFiles()..sort());
    final missing = expected.where((e) => !onDisk.contains(e)).toList();
    final orphans = onDisk.where((e) => !expected.contains(e)).toList();
    expect(missing, isEmpty, reason: 'لقطاتٌ ناقصة: $missing');
    expect(orphans, isEmpty, reason: 'لقطاتٌ يتيمة: $orphans');
    expect(onDisk.length, expected.length);
  });

  test('حجمُ كلِّ لقطةٍ ≤ 150KB ومجموعُها ≤ 6MB', () {
    var total = 0;
    for (final name in onDisk) {
      final len = File('$kGoldenDir/$name').lengthSync();
      total += len;
      expect(len, lessThanOrEqualTo(kGoldenMaxFileBytes), reason: name);
    }
    expect(total, lessThanOrEqualTo(kGoldenMaxTotalBytes));
  });
}
