// The loader/validator: it must REJECT a broken output.
import 'dart:convert';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

KbCard c(String id, KbKind kind, {String? perm, String? screen}) => KbCard(
      id: id,
      kind: kind,
      title: 't $id',
      body: 'b $id',
      keywords: const [],
      requiresPermission: perm,
      screenRef: screen,
      anchors: const [KbAnchor(file: 'lib/a.dart', symbol: 'X')],
      risk: KbRisk.low,
      phase: 1,
      source: KbSource.manual,
      scenarios: const [],
    );

List<KbCard> good() => [
      c('screen.pos', KbKind.screen, screen: 'pos'),
      c('perm.pos_access', KbKind.permission),
      c('proc.demo', KbKind.procedure, perm: 'pos_access', screen: 'pos'),
    ];

Map<String, Object?> doc(List<KbCard> cards) =>
    jsonDecode(encodeKb(cards)) as Map<String, Object?>;

void main() {
  test('a good document loads and indexes by id/kind', () {
    final idx = KbIndex.parse(encodeKb(good()));
    expect(idx.cards.length, 3);
    expect(idx.byId('proc.demo')!.requiresPermission, 'pos_access');
    expect(idx.ofKind(KbKind.screen).single.id, 'screen.pos');
    expect(idx.count, 3);
    expect(idx.contentHash, kbContentHash(good()));
  });

  test('encoding is deterministic, LF only, one card per line', () {
    expect(encodeKb(good()), encodeKb(good()));
    expect(encodeKb(good()).contains('\r'), isFalse);
    expect(encodeKb(good()).split('\n').length, greaterThan(good().length));
  });

  test('duplicate id is rejected', () {
    final cards = [...good(), c('proc.demo', KbKind.concept)];
    expect(() => KbIndex.fromJson(doc(cards)),
        throwsA(isA<KbFormatException>()));
  });

  test('unknown screenRef is rejected', () {
    final cards = [...good(), c('proc.x', KbKind.procedure, screen: 'nowhere')];
    expect(() => KbIndex.fromJson(doc(cards)),
        throwsA(isA<KbFormatException>()));
  });

  test('unknown requiresPermission is rejected', () {
    final cards = [
      ...good(),
      c('proc.x', KbKind.procedure, perm: 'ghost_permission'),
    ];
    expect(() => KbIndex.fromJson(doc(cards)),
        throwsA(isA<KbFormatException>()));
  });

  test('wrong schema version is rejected', () {
    final d = doc(good())..['kbSchemaVersion'] = kbSchemaVersion + 1;
    expect(() => KbIndex.fromJson(d), throwsA(isA<KbFormatException>()));
  });

  test('wrong count is rejected', () {
    final d = doc(good())..['count'] = 99;
    expect(() => KbIndex.fromJson(d), throwsA(isA<KbFormatException>()));
  });

  test('wrong content hash is rejected', () {
    final d = doc(good())..['contentHash'] = 'f' * 64;
    expect(() => KbIndex.fromJson(d), throwsA(isA<KbFormatException>()));
  });

  test('a tampered card body fails the hash', () {
    final d = doc(good());
    ((d['cards'] as List).first as Map)['body'] = 'tampered';
    expect(() => KbIndex.fromJson(d), throwsA(isA<KbFormatException>()));
  });

  test('missing field in a card is rejected', () {
    final d = doc(good());
    ((d['cards'] as List).first as Map).remove('title');
    expect(() => KbIndex.fromJson(d), throwsA(isA<KbFormatException>()));
  });

  test('not JSON / not an object is rejected', () {
    expect(() => KbIndex.parse('nope'), throwsA(isA<KbFormatException>()));
    expect(() => KbIndex.parse('[]'), throwsA(isA<KbFormatException>()));
  });

  test('top-level keys are exact', () {
    final d = doc(good())..['extra'] = 1;
    expect(() => KbIndex.fromJson(d), throwsA(isA<KbFormatException>()));
  });
}
