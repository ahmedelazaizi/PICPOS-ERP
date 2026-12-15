/// Turns an arbitrary error into one short line that is safe for the
/// diagnostics log (`picpos_login_log_server.txt`): the type name plus the
/// first line of its text, with secrets and personal data masked and the
/// whole cut at [maxLength] characters.
///
/// It is a best-effort mask on top of the real rule: callers log only a
/// command's type and id, never its parameters.
abstract final class DiagnosticText {
  static const maxLength = 200;

  /// `password=...`, `token: ...`, `Authorization: Bearer ...` and the like.
  static final RegExp _secretPair = RegExp(
    r'(pass(?:word|wd)?|pwd|pin|token|secret|api[_-]?key|private[_-]?key|key|signature|sig|authorization|bearer|cookie|credential)s?(\s*[:=]\s*(?:bearer\s+)?)\S+',
    caseSensitive: false,
  );
  static final RegExp _email = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');
  static final RegExp _longToken = RegExp(r'[A-Za-z0-9+/_=-]{24,}');
  static final RegExp _longNumber = RegExp(r'\d{7,}');

  /// `Type: first line of the message`, masked and at most [maxLength]
  /// characters (the type name included).
  static String of(Object error) {
    var text = '$error'.split('\n').first.trim();
    text = text.replaceAllMapped(
      _secretPair,
      (m) => '${m.group(1)}${m.group(2)}***',
    );
    text = text
        .replaceAll(_email, '<email>')
        .replaceAll(_longToken, '<redacted>')
        .replaceAll(_longNumber, '<number>');
    final line = '${error.runtimeType}: $text';
    final runes = line.runes;
    return runes.length <= maxLength
        ? line
        : String.fromCharCodes(runes.take(maxLength));
  }
}
