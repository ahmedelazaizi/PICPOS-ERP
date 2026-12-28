import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// عنوان بريد مفحوص. CR أو LF فيه يضيف سطر ترويسة أو أمراً إلى الخادم، فيُرفض
/// عند الإنشاء لا عند الإرسال.
class MailAddress {
  MailAddress(this.email, {this.name}) {
    if (email.length > 254 || !_pattern.hasMatch(email)) {
      throw FormatException('Invalid mail address', email);
    }
    _rejectControl(name ?? '', 'name');
  }

  /// ASCII وحده: عنوان بأحرف عربية يتطلب امتداداً لا تدعمه كل الخوادم.
  static final RegExp _pattern = RegExp(
      r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*$");

  final String email;
  final String? name;

  String get _header {
    final label = name;
    return label == null || label.isEmpty
        ? '<$email>'
        : '${_encodedWords(label)}\r\n <$email>';
  }

  @override
  String toString() => email;
}

class MailAttachment {
  MailAttachment({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
  }) {
    _rejectControl(fileName, 'fileName');
    if (fileName.isEmpty || fileName.length > 150) {
      throw FormatException('Invalid attachment name', fileName);
    }
    if (!RegExp(r'^[a-z]+/[A-Za-z0-9.+-]+$').hasMatch(mimeType)) {
      throw FormatException('Invalid MIME type', mimeType);
    }
  }

  final String fileName;
  final String mimeType;
  final Uint8List bytes;
}

/// رسالة نصية بمرفقات. كل النصوص UTF-8، والأسطر ASCII لا تتجاوز 76 حرفاً في
/// المحتوى، فتمر من أي خادم.
class MailMessage {
  MailMessage({
    required this.from,
    required this.to,
    required this.subject,
    required this.text,
    this.attachments = const [],
    DateTime? date,
  }) : date = date ?? DateTime.now() {
    if (to.isEmpty) throw const FormatException('No recipients');
    _rejectControl(subject, 'subject');
  }

  final MailAddress from;
  final List<MailAddress> to;
  final String subject;
  final String text;
  final List<MailAttachment> attachments;
  final DateTime date;

  Uint8List encode() {
    final token = _token();
    final boundary = '=_picpos_$token';
    final out = BytesBuilder(copy: false);
    void line([String text = '']) => out.add(ascii.encode('$text\r\n'));

    line('From: ${from._header}');
    line('To: ${to.map((a) => a._header).join(',\r\n ')}');
    line('Subject: ${_encodedWords(subject)}');
    line('Date: ${_rfc5322(date)}');
    line('Message-ID: <$token@${from.email.split('@').last}>');
    line('MIME-Version: 1.0');
    line('Content-Type: multipart/mixed;');
    line(' boundary="$boundary"');
    line();
    line('--$boundary');
    line('Content-Type: text/plain; charset=utf-8');
    line('Content-Transfer-Encoding: base64');
    line();
    _base64Lines(utf8.encode(text), out);
    for (final a in attachments) {
      line('--$boundary');
      line('Content-Type: ${a.mimeType}');
      line('Content-Transfer-Encoding: base64');
      line('Content-Disposition: attachment;');
      line(" filename*=UTF-8''${_parameter(a.fileName)}");
      line();
      _base64Lines(a.bytes, out);
    }
    line('--$boundary--');
    return out.takeBytes();
  }
}

void _rejectControl(String value, String what) {
  if (value.codeUnits.any((c) => c < 0x20 || c == 0x7f)) {
    throw FormatException('Control character in mail $what');
  }
}

String _token() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// 57 بايتاً تصير 76 حرفاً بالضبط.
void _base64Lines(List<int> bytes, BytesBuilder out) {
  for (var i = 0; i < bytes.length; i += 57) {
    final chunk = bytes.sublist(i, min(i + 57, bytes.length));
    out.add(ascii.encode('${base64.encode(chunk)}\r\n'));
  }
}

/// RFC 2047. تُقسَّم الكلمة عند حدود الأحرف: قسم حرف عربي بين كلمتين يفسده.
String _encodedWords(String value) {
  // تصير 56 حرفاً، ومع الغلاف واسم الترويسة سطر دون 78.
  const maxBytes = 42;
  final words = <String>[];
  var chunk = <int>[];
  void flush() {
    words.add('=?UTF-8?B?${base64.encode(chunk)}?=');
    chunk = <int>[];
  }

  for (final rune in value.runes) {
    final bytes = utf8.encode(String.fromCharCode(rune));
    if (chunk.length + bytes.length > maxBytes) flush();
    chunk.addAll(bytes);
  }
  if (chunk.isNotEmpty) flush();
  return words.join('\r\n ');
}

/// RFC 2231. `encodeComponent` يترك الأقواس وأخواتها، وهي في الترويسة تعليق أو
/// فاصل يقص برنامج البريد الاسم عنده.
String _parameter(String value) => Uri.encodeComponent(value).replaceAllMapped(
    RegExp(r"['()*]"),
    (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase()}');

String _rfc5322(DateTime moment) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  String two(int v) => v.toString().padLeft(2, '0');
  final t = moment.toUtc();
  return '${days[t.weekday - 1]}, ${two(t.day)} ${months[t.month - 1]} '
      '${t.year} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} +0000';
}