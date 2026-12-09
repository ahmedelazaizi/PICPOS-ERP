import 'dart:convert';

import 'kb_card.dart';
import 'sha256.dart';

/// Version of the `kb.json` layout. Bump it with any structural change.
/// 2: optional per-card `action` (deep links).
const int kbSchemaVersion = 2;

/// SHA-256 of the canonical JSON of [cards] (in the given order).
String kbContentHash(List<KbCard> cards) => sha256Hex(
    utf8.encode(jsonEncode([for (final c in cards) c.toJson()])));

/// The `kb.json` text: one card per line, LF endings, trailing newline.
/// Deterministic: the committed asset is compared to a regeneration.
String encodeKb(List<KbCard> cards) {
  final b = StringBuffer()
    ..write('{\n')
    ..write('"kbSchemaVersion": $kbSchemaVersion,\n')
    ..write('"count": ${cards.length},\n')
    ..write('"contentHash": "${kbContentHash(cards)}",\n')
    ..write('"cards": [\n');
  for (var i = 0; i < cards.length; i++) {
    b.write(jsonEncode(cards[i].toJson()));
    b.write(i == cards.length - 1 ? '\n' : ',\n');
  }
  b.write(']\n}\n');
  return b.toString();
}

/// A validated, read-only view of a knowledge-base document. Loading REJECTS
/// a broken document: duplicate id, unknown screen/permission reference,
/// missing field, wrong version/count/fingerprint.
class KbIndex {
  KbIndex._(this.cards, this.contentHash, this._byId);

  final List<KbCard> cards;
  final String contentHash;
  final Map<String, KbCard> _byId;

  int get count => cards.length;

  KbCard? byId(String id) => _byId[id];

  List<KbCard> ofKind(KbKind kind) =>
      [for (final c in cards) if (c.kind == kind) c];

  /// Screen ids known to the document (cards of kind `screen`).
  Set<String> get screenIds => {
        for (final c in cards)
          if (c.kind == KbKind.screen && c.screenRef != null) c.screenRef!,
      };

  factory KbIndex.parse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException catch (e) {
      throw KbFormatException('kb.json is not valid JSON: ${e.message}');
    }
    return KbIndex.fromJson(json);
  }

  factory KbIndex.fromJson(Object? json) {
    if (json is! Map) throw KbFormatException('kb.json must be an object');
    const keys = {'kbSchemaVersion', 'count', 'contentHash', 'cards'};
    for (final k in json.keys) {
      if (!keys.contains(k)) throw KbFormatException('unknown top-level "$k"');
    }
    if (json['kbSchemaVersion'] != kbSchemaVersion) {
      throw KbFormatException(
          'unsupported kbSchemaVersion ${json['kbSchemaVersion']} '
          '(expected $kbSchemaVersion)');
    }
    final raw = json['cards'];
    if (raw is! List) throw KbFormatException('"cards" must be a list');
    final cards = [for (final c in raw) KbCard.fromJson(c)];
    if (json['count'] != cards.length) {
      throw KbFormatException(
          'count ${json['count']} != ${cards.length} cards');
    }
    final hash = kbContentHash(cards);
    if (json['contentHash'] != hash) {
      throw KbFormatException('contentHash mismatch: the cards were altered');
    }

    final byId = <String, KbCard>{};
    for (final c in cards) {
      if (byId.containsKey(c.id)) {
        throw KbFormatException('duplicate card id "${c.id}"');
      }
      byId[c.id] = c;
    }
    final screens = {
      for (final c in cards)
        if (c.kind == KbKind.screen && c.screenRef != null) c.screenRef!,
    };
    for (final c in cards) {
      if (c.kind == KbKind.screen && c.screenRef == null) {
        throw KbFormatException('screen card ${c.id} has no screenRef');
      }
      final s = c.screenRef;
      if (s != null && !screens.contains(s)) {
        throw KbFormatException('card ${c.id}: unknown screenRef "$s"');
      }
      final p = c.requiresPermission;
      if (p != null && !byId.containsKey('perm.$p')) {
        throw KbFormatException(
            'card ${c.id}: requiresPermission "$p" has no permission card');
      }
      final a = c.action;
      if (a != null) {
        if (!screens.contains(a.screenRef)) {
          throw KbFormatException(
              'card ${c.id}: action screenRef "${a.screenRef}" is unknown');
        }
        final ap = a.requiresPermission;
        if (ap != null && !byId.containsKey('perm.$ap')) {
          throw KbFormatException(
              'card ${c.id}: action permission "$ap" has no permission card');
        }
      }
    }
    return KbIndex._(List.unmodifiable(cards), hash, byId);
  }
}
