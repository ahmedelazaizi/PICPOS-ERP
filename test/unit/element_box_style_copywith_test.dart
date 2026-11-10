import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/element_box_style.dart';

/// تعديلُ لونٍ أو إطارٍ من لوحة الخصائص يجب ألا يُسقط علاماتِ التخطيط
/// (`stack` / `hideWhenZero` / `hideWhenEmpty` / `group`) — وإلا يفقد قالبٌ
/// جاهزٌ انطواءَ كتله الفارغة بمجرّد تلوين أحد عناصره.
void main() {
  const tied = ElementBoxStyle(
    fillHex: '#112233',
    borderHex: '#445566',
    borderWidth: 1.5,
    radiusMm: 2,
    stack: 'party',
    hideWhenZero: true,
    hideWhenEmpty: true,
    group: 'customer',
  );

  void expectFlagsKept(ElementBoxStyle s) {
    expect(s.stack, 'party');
    expect(s.hideWhenZero, isTrue);
    expect(s.hideWhenEmpty, isTrue);
    expect(s.group, 'customer');
  }

  test('copyWith changes only the named decoration field', () {
    final s = tied.copyWith(fillHex: '#FFFFFF');
    expect(s.fillHex, '#FFFFFF');
    expect(s.borderHex, '#445566');
    expect(s.borderWidth, 1.5);
    expect(s.radiusMm, 2);
    expectFlagsKept(s);
  });

  test('every decoration edit keeps the layout flags', () {
    expectFlagsKept(tied.copyWith(borderHex: '#000000'));
    expectFlagsKept(tied.copyWith(borderWidth: 3));
    expectFlagsKept(tied.copyWith(radiusMm: 5));
    expectFlagsKept(tied.copyWith(strokePt: 1.2));
    expectFlagsKept(tied.copyWith(dash: 'dashed'));
  });

  test('flags survive a storage round trip after an edit', () {
    final edited = tied.copyWith(fillHex: '#ABCDEF');
    final back = ElementBoxStyle.fromStorage(
      extraStyles: _encode(edited.toJson()),
    );
    expect(back.fillHex, '#ABCDEF');
    expectFlagsKept(back);
  });
}

String _encode(Map<String, Object> m) {
  final parts = m.entries.map((e) {
    final v = e.value;
    return '"${e.key}":${v is String ? '"$v"' : v}';
  });
  return '{${parts.join(',')}}';
}
