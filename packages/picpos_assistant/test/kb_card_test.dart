// The card model: strict parsing, stable JSON shape, round trip.
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

Map<String, Object?> card({Map<String, Object?> patch = const {}}) => {
      'id': 'proc.demo',
      'kind': 'procedure',
      'title': 'عنوان',
      'body': 'نص',
      'steps': <String>['خطوة'],
      'keywords': <String>['كلمة'],
      'requiresPermission': null,
      'screenRef': null,
      'anchors': <Object?>[
        {'file': 'lib/a.dart', 'symbol': 'Foo'},
      ],
      'risk': 'low',
      'phase': 1,
      'source': 'manual',
      'scenarios': <String>['S01'],
      ...patch,
    };

void main() {
  test('round trip keeps every field and the key order', () {
    final c = KbCard.fromJson(card());
    expect(c.toJson().keys.toList(), [
      'id', 'kind', 'title', 'body', 'steps', 'keywords',
      'requiresPermission', 'screenRef', 'anchors', 'risk', 'phase',
      'source', 'scenarios',
    ]);
    expect(KbCard.fromJson(c.toJson()).toJson(), c.toJson());
  });

  test('every kind is accepted', () {
    for (final k in KbKind.values) {
      expect(KbCard.fromJson(card(patch: {'kind': k.name})).kind, k);
    }
    expect(KbKind.values.map((k) => k.name), [
      'screen', 'permission', 'message', 'purpose', 'status', 'procedure',
      'concept', 'limit',
    ]);
  });

  final broken = <String, Map<String, Object?>>{
    'unknown key': {'extra': 1},
    'empty id': {'id': ''},
    'bad id characters': {'id': 'Bad Id'},
    'empty title': {'title': '  '},
    'empty body': {'body': ''},
    'unknown kind': {'kind': 'model'},
    'unknown risk': {'risk': 'extreme'},
    'unknown source': {'source': 'ai'},
    'phase out of range': {'phase': 4},
    'phase not int': {'phase': '1'},
    'no anchors': {'anchors': <Object?>[]},
    'anchor without file': {
      'anchors': <Object?>[
        {'symbol': 'X'}
      ]
    },
    'anchor with both symbol and value': {
      'anchors': <Object?>[
        {'file': 'a', 'symbol': 'X', 'value': 'Y'}
      ]
    },
    'anchor with neither': {
      'anchors': <Object?>[
        {'file': 'a'}
      ]
    },
    'bad scenario id': {'scenarios': <String>['X1']},
    'steps not strings': {'steps': <Object?>[1]},
  };
  broken.forEach((name, patch) {
    test('rejects: $name', () {
      expect(() => KbCard.fromJson(card(patch: patch)),
          throwsA(isA<KbFormatException>()));
    });
  });

  test('missing required field is rejected', () {
    for (final k in ['id', 'kind', 'title', 'body', 'anchors']) {
      final m = card()..remove(k);
      expect(() => KbCard.fromJson(m), throwsA(isA<KbFormatException>()),
          reason: k);
    }
  });
}
