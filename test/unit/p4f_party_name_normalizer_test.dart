import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/party_name_normalizer.dart';

void main() {
  test('001: party names match under the approved normalization rules', () {
    const examples = <String, String>{
      'أحمد': 'احمد',
      'إيمان': 'ايمان',
      'آدم': 'ادم',
      'مؤسسة': 'مؤسسه',
      'مصطفى': 'مصطفي',
      '  محمد  علي\u00a0': 'محمد علي',
      'مُحَمَّـد': 'محمد',
      'Ahmed ALI': 'ahmed ali',
      '': '',
    };
    for (final entry in examples.entries) {
      expect(normalizePartyName(entry.key), entry.value, reason: entry.key);
    }
    expect(normalizePartyName('أحمد'), normalizePartyName('احمد'));
    expect(normalizePartyName('أحمد'), isNot(normalizePartyName('محمد')));
  });
}
