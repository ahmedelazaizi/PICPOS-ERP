/// The host's effective edition (LITE-3, F-12) as the phone sees it.
///
/// The desktop host returns `edition_effective` (`lite` | `full`) and
/// `edition_blocked_modules` (`accounting`, `fixed_assets`, `hr`, `einvoice`)
/// in `POST /api/auth/session`, `GET /api/m1/wh/session` and the `policy` of
/// `GET /api/m1/pos/bootstrap`. The phone only HIDES what the edition lacks;
/// the host is what actually refuses (403 `edition_not_enabled`).
///
/// Strictly additive and tolerant: an older host sends neither field, and any
/// missing, mistyped or unknown value reads as [full] (nothing is hidden).
library;

class EditionInfo {
  const EditionInfo._(this.edition, this.blockedModules);

  static const editionLite = 'lite';
  static const editionFull = 'full';

  /// Nothing hidden: the value for an absent or unreadable field.
  static const full = EditionInfo._(editionFull, <String>[]);

  /// `lite` or `full`.
  final String edition;

  /// Modules the host refuses in this edition.
  final List<String> blockedModules;

  bool get isLite => edition == editionLite;

  /// Whether the feature of [module] is outside this edition.
  bool isBlocked(String module) => isLite && blockedModules.contains(module);

  /// A host of the Lite edition and the modules it refuses. Non-string items
  /// are ignored; duplicates are collapsed.
  factory EditionInfo.lite(Iterable<Object?> blockedModules) =>
      EditionInfo._(editionLite, List.unmodifiable(<String>{for (final m in blockedModules) if (m is String) m}));

  /// Reads the two fields from [json] (a decoded response object or policy
  /// map). Anything but a Map with `edition_effective == 'lite'` is [full].
  factory EditionInfo.fromJson(Object? json) {
    if (json is! Map) return full;
    if (json['edition_effective'] != editionLite) return full;
    final blocked = json['edition_blocked_modules'];
    return EditionInfo.lite(blocked is List ? blocked : const <Object?>[]);
  }

  Map<String, Object> toJson() => {
        'edition_effective': edition,
        'edition_blocked_modules': blockedModules,
      };

  @override
  bool operator ==(Object other) =>
      other is EditionInfo &&
      other.edition == edition &&
      other.blockedModules.length == blockedModules.length &&
      [for (var i = 0; i < blockedModules.length; i++) other.blockedModules[i] == blockedModules[i]].every((e) => e);

  @override
  int get hashCode => Object.hash(edition, Object.hashAll(blockedModules));

  @override
  String toString() => 'EditionInfo($edition, $blockedModules)';
}
