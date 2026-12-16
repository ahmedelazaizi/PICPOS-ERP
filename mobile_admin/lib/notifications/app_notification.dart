/// What a notification is about. The text is built from this code at display
/// time, so a language change re-words the whole list.
enum NotificationKind {
  approval,
  officeOffline,
  staleData,
  unverified,
  commandDone,
  commandRejected,
  commandExpired,
}

/// One entry of the in-app notification center.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.at,
    this.arg,
    this.sub,
    this.minutes,
    this.read = false,
  });

  /// Unique within the list: the same id is never added twice.
  final String id;
  final NotificationKind kind;
  final DateTime at;

  /// Free text of the event: an approval's reference and summary, or the
  /// reason of a refused command.
  final String? arg;

  /// The approvals snapshot kind of an approval request.
  final String? sub;

  /// Minutes of a stale / offline notice at the moment it was raised.
  final int? minutes;
  final bool read;

  AppNotification asRead() => AppNotification(
    id: id,
    kind: kind,
    at: at,
    arg: arg,
    sub: sub,
    minutes: minutes,
    read: true,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'k': kind.name,
    'at': at.millisecondsSinceEpoch,
    'arg': arg,
    'sub': sub,
    'min': minutes,
    'read': read,
  };

  /// Null for an entry that cannot be read (a newer or damaged record).
  static AppNotification? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final kind = NotificationKind.values.where((k) => k.name == raw['k']);
    final at = raw['at'];
    final id = raw['id'];
    if (kind.isEmpty || at is! int || id is! String) return null;
    return AppNotification(
      id: id,
      kind: kind.first,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      arg: raw['arg'] as String?,
      sub: raw['sub'] as String?,
      minutes: raw['min'] as int?,
      read: raw['read'] == true,
    );
  }
}
