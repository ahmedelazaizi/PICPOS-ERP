// توصيلُ بطاقة ربط البيع النقدي: البطاقةُ في قسم البيع السريع، وبلا استيرادٍ
// من `data/database` في ملفّها، ولا أثرَ لتنبيه الاسم الحرّ المحذوف.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('البطاقةُ ضمن قسم البيع السريع', () {
    final s =
        _read('lib/presentation/settings_picpos/screens/settings_picpos_sections_core.dart');
    expect(s, contains('const WalkInCashLinkCard()'));
  });

  test('ملفُّ البطاقة لا يستورد lib/data/database', () {
    expect(
      _read('lib/presentation/settings_picpos/widgets/walk_in_cash_link_card.dart'),
      isNot(contains('data/database/')),
    );
  });

  test('لا أثرَ لتنبيه الاسم الحرّ المحذوف في lib', () {
    final hits = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final s = f.readAsStringSync();
      if (s.contains('walk_in_name_match') ||
          s.contains('promptWalkInNameMatch') ||
          s.contains('walk_in_match_prompt')) {
        hits.add(f.path);
      }
    }
    expect(hits, isEmpty);
  });
}