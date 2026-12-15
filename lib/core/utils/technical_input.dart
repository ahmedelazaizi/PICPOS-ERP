/// Strips what must never live inside a technical value (address, id, key):
/// every kind of whitespace, new lines and the invisible direction marks that
/// a copy from a chat or a web page drags along.
String sanitizeTechnicalInput(String raw) => raw.replaceAll(_junk, '');

final RegExp _junk = RegExp(
  r'[\s\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]',
  unicode: true,
);
