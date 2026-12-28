import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'mime_message.dart';

/// لا خيار بلا تشفير.
enum SmtpSecurity {
  /// TLS من أول بايت، ومنفذه المعتاد 465.
  implicitTls,

  /// اتصال يُرقّى قبل الدخول، ومنفذه المعتاد 587.
  startTls,
}

class SmtpAccount {
  const SmtpAccount({
    required this.host,
    required this.port,
    required this.security,
    required this.username,
    required this.password,
    required this.from,
  });

  final String host;
  final int port;
  final SmtpSecurity security;
  final String username;
  final String password;
  final MailAddress from;

  /// بلا كلمة المرور: قد يُطبع في سجل.
  @override
  String toString() => 'SmtpAccount($username@$host:$port, ${security.name})';
}

enum SmtpRecipientStatus {
  accepted,

  /// رد 4xx: يُعاد لاحقاً.
  deferred,

  /// رد 5xx: لا يُعاد.
  rejected,

  /// انقطع الاتصال بعد إرسال المحتوى وقبل الرد: قد تكون وصلت، فلا تُعاد آلياً.
  unknown,
}

class SmtpRecipientResult {
  const SmtpRecipientResult(this.status, [this.code]);

  factory SmtpRecipientResult._of(int code) => SmtpRecipientResult(
        switch (code ~/ 100) {
          2 => SmtpRecipientStatus.accepted,
          4 => SmtpRecipientStatus.deferred,
          _ => SmtpRecipientStatus.rejected,
        },
        code,
      );

  final SmtpRecipientStatus status;

  /// رد الخادم. فارغ حين لم يصل رد.
  final int? code;
}

enum SmtpFailureKind {
  /// تعذر الاتصال أو انقطع قبل اكتمال المحتوى.
  connection,

  /// شهادة غير موثوقة أو لا تطابق اسم الخادم، أو فشل التشفير.
  untrustedServer,

  /// الخادم لا يعرض STARTTLS.
  encryptionUnavailable,

  /// اسم المستخدم أو كلمة المرور مرفوض. لا يُعاد: التكرار يقفل الحساب.
  credentialsRejected,

  /// لا PLAIN ولا LOGIN (يشترط OAuth مثلاً).
  loginMethodUnsupported,

  /// رفض مؤقت 4xx قبل أي مستلم.
  temporary,

  /// رفض نهائي 5xx أو رد غير مفهوم.
  refused,
}

/// فشل قبل تسليم الرسالة لأي مستلم. لا يحمل نص الخادم في مرحلة الدخول: قد
/// يردد ما أُرسل إليه.
class SmtpFailure implements Exception {
  const SmtpFailure(this.kind, {this.code, this.detail});

  final SmtpFailureKind kind;
  final int? code;
  final String? detail;

  bool get isRetryable =>
      kind == SmtpFailureKind.connection || kind == SmtpFailureKind.temporary;

  @override
  String toString() => [
        'SmtpFailure(${kind.name}',
        if (code != null) ', $code',
        if (detail != null) ', $detail',
        ')',
      ].join();
}

/// عميل SMTP صغير بـ`dart:io`: يرسل رسالة واحدة في اتصال واحد.
class SmtpClient {
  const SmtpClient({
    this.timeout = const Duration(seconds: 30),
    this.deliveryTimeout = const Duration(minutes: 5),
    @visibleForTesting this.trust,
  });

  final Duration timeout;

  /// مهلة الرد بعد المحتوى: الخادم يفحص المرفق قبل أن يرد.
  final Duration deliveryTimeout;

  /// شهادات موثوقة لخادم الاختبار. `null` = شهادات النظام.
  final SecurityContext? trust;

  /// نتيجة كل مستلم بعنوانه. يرمي [SmtpFailure] لما يفشل قبل المستلمين.
  Future<Map<String, SmtpRecipientResult>> send(
    SmtpAccount account,
    MailMessage message,
  ) async {
    final content = dotStuffed(message.encode());
    final link = await _connect(account);
    try {
      await _logIn(link, account);
      return await _deliver(link, message, content);
    } finally {
      link.close();
    }
  }

  // ── الاتصال والتشفير ─────────────────────────────────────────────────────

  Future<_SmtpLink> _connect(SmtpAccount account) async {
    if (account.security == SmtpSecurity.implicitTls) {
      final link = _SmtpLink(await _guardTls(() => SecureSocket.connect(
            account.host,
            account.port,
            context: trust,
            timeout: timeout,
          )));
      return _greeted(link);
    }
    final Socket plain;
    try {
      plain =
          await Socket.connect(account.host, account.port, timeout: timeout);
    } on SocketException catch (e) {
      throw SmtpFailure(SmtpFailureKind.connection, detail: e.message);
    }
    final link = await _greeted(_SmtpLink(plain));
    try {
      if (!link.capabilities.contains('STARTTLS')) {
        throw const SmtpFailure(SmtpFailureKind.encryptionUnavailable);
      }
      _require(await link.command('STARTTLS', timeout), 220);
      // القارئ الجديد يبدأ فارغاً: ما وصل قبل التشفير قد يكون مدسوساً فيُهمل.
      link.detach();
      final secure = _SmtpLink(await _guardTls(() => SecureSocket.secure(
            plain,
            host: account.host,
            context: trust,
          ).timeout(timeout)));
      try {
        await _hello(secure);
      } catch (_) {
        secure.close();
        rethrow;
      }
      return secure;
    } catch (_) {
      link.close();
      rethrow;
    }
  }

  Future<_SmtpLink> _greeted(_SmtpLink link) async {
    try {
      _require(await link.reply(timeout), 220);
      await _hello(link);
      return link;
    } catch (_) {
      link.close();
      rethrow;
    }
  }

  Future<void> _hello(_SmtpLink link) async {
    final reply = await link.command('EHLO ${link.localName}', timeout);
    _require(reply, 250);
    link.capabilities = {
      for (final line in reply.lines.skip(1)) line.trim().toUpperCase(),
    };
  }

  static Future<SecureSocket> _guardTls(
    Future<SecureSocket> Function() open,
  ) async {
    try {
      return await open();
    } on TlsException catch (e) {
      throw SmtpFailure(SmtpFailureKind.untrustedServer, detail: e.message);
    } on SocketException catch (e) {
      throw SmtpFailure(SmtpFailureKind.connection, detail: e.message);
    } on TimeoutException {
      throw const SmtpFailure(SmtpFailureKind.connection, detail: 'timeout');
    }
  }

  // ── الدخول ───────────────────────────────────────────────────────────────

  Future<void> _logIn(_SmtpLink link, SmtpAccount account) async {
    final methods = {
      for (final c in link.capabilities)
        if (c.startsWith('AUTH ') || c.startsWith('AUTH='))
          ...c.substring(5).split(' '),
    };
    String encoded(String value) => base64.encode(utf8.encode(value));
    if (methods.contains('PLAIN')) {
      final secret = encoded('\u0000${account.username}\u0000${account.password}');
      _requireLogin(await link.command('AUTH PLAIN $secret', timeout), 235);
    } else if (methods.contains('LOGIN')) {
      _requireLogin(await link.command('AUTH LOGIN', timeout), 334);
      _requireLogin(
          await link.command(encoded(account.username), timeout), 334);
      _requireLogin(
          await link.command(encoded(account.password), timeout), 235);
    } else {
      throw const SmtpFailure(SmtpFailureKind.loginMethodUnsupported);
    }
  }

  static void _requireLogin(_SmtpReply reply, int wanted) {
    if (reply.code == wanted) return;
    throw SmtpFailure(
      reply.isTemporary
          ? SmtpFailureKind.temporary
          : SmtpFailureKind.credentialsRejected,
      code: reply.code,
    );
  }

  static void _require(_SmtpReply reply, int wanted) {
    if (reply.code == wanted) return;
    throw SmtpFailure(
      reply.isTemporary ? SmtpFailureKind.temporary : SmtpFailureKind.refused,
      code: reply.code,
      detail: reply.lines.first,
    );
  }

  // ── الإرسال ──────────────────────────────────────────────────────────────

  Future<Map<String, SmtpRecipientResult>> _deliver(
    _SmtpLink link,
    MailMessage message,
    Uint8List content,
  ) async {
    _require(
        await link.command('MAIL FROM:<${message.from.email}>', timeout), 250);
    final results = <String, SmtpRecipientResult>{};
    for (final email in {for (final a in message.to) a.email}) {
      final reply = await link.command('RCPT TO:<$email>', timeout);
      results[email] = SmtpRecipientResult._of(reply.code);
    }
    final accepted = [
      for (final MapEntry(:key, :value) in results.entries)
        if (value.status == SmtpRecipientStatus.accepted) key,
    ];
    if (accepted.isEmpty) return results;

    void settle(SmtpRecipientResult result) {
      for (final email in accepted) {
        results[email] = result;
      }
    }

    final ready = await link.command('DATA', timeout);
    if (ready.code != 354) {
      settle(SmtpRecipientResult._of(ready.code));
      return results;
    }
    // انقطاع هنا آمن للإعادة: الخادم لا يسلّم رسالة بلا سطر نهايتها.
    await link.write(content, deliveryTimeout);
    try {
      await link.write(ascii.encode('.\r\n'), timeout);
      settle(SmtpRecipientResult._of((await link.reply(deliveryTimeout)).code));
    } on SmtpFailure {
      settle(const SmtpRecipientResult(SmtpRecipientStatus.unknown));
    }
    return results;
  }
}

/// يضاعف النقطة أول كل سطر، وينهي المحتوى بسطر كامل: سطر من نقطة وحدها يعني
/// نهاية الرسالة عند الخادم.
@visibleForTesting
Uint8List dotStuffed(List<int> content) {
  const dot = 0x2e, lf = 0x0a, cr = 0x0d;
  final out = BytesBuilder(copy: false);
  var start = 0;
  for (var i = 0; i < content.length; i++) {
    if (content[i] == dot && (i == 0 || content[i - 1] == lf)) {
      out
        ..add(content.sublist(start, i))
        ..addByte(dot);
      start = i;
    }
  }
  out.add(content.sublist(start));
  if (content.isNotEmpty && content.last != lf) out.add(const [cr, lf]);
  return out.takeBytes();
}

class _SmtpReply {
  const _SmtpReply(this.code, this.lines);

  final int code;
  final List<String> lines;

  bool get isTemporary => code ~/ 100 == 4;
}

/// اتصال واحد: أوامر تُكتب وردود تُقرأ سطراً سطراً.
class _SmtpLink {
  _SmtpLink(this._socket) {
    // خطأ الكتابة يصل من هنا أيضاً، وقد عولج عند القراءة.
    _socket.done.ignore();
    _subscription = _socket.listen(
      _received,
      onError: (Object _) => _end(),
      onDone: _end,
      cancelOnError: true,
    );
  }

  /// رد بلا نهاية من خادم معطوب لا يملأ الذاكرة.
  static const int _maxReply = 64 * 1024;

  final Socket _socket;
  late final StreamSubscription<Uint8List> _subscription;
  final List<int> _buffer = [];
  final List<String> _lines = [];
  final List<_SmtpReply> _replies = [];
  Completer<void>? _waiting;
  bool _ended = false;

  Set<String> capabilities = const {};

  /// عنوان الجهاز بصيغته الحرفية: لا اسم نطاق له، والاسم المختلق يُرفض أحياناً.
  String get localName {
    final address = _socket.address;
    return address.type == InternetAddressType.IPv6
        ? '[IPv6:${address.address.split('%').first}]'
        : '[${address.address}]';
  }

  void _received(Uint8List data) {
    for (final byte in data) {
      if (byte != 0x0a) {
        _buffer.add(byte);
        continue;
      }
      _line(utf8.decode(_buffer, allowMalformed: true).trimRight());
      _buffer.clear();
    }
    if (_buffer.length > _maxReply || _lines.length > 1000) {
      _socket.destroy();
      _end();
    }
  }

  void _line(String line) {
    final code = line.length < 3 ? null : int.tryParse(line.substring(0, 3));
    if (code == null) {
      _socket.destroy();
      return _end();
    }
    _lines.add(line.length > 4 ? line.substring(4) : '');
    if (line.length > 3 && line[3] == '-') return;
    _replies.add(_SmtpReply(code, [..._lines]));
    _lines.clear();
    _wake();
  }

  void _end() {
    _ended = true;
    _wake();
  }

  void _wake() {
    _waiting?.complete();
    _waiting = null;
  }

  Future<_SmtpReply> reply(Duration timeout) async {
    if (_replies.isEmpty && !_ended) {
      final waiting = _waiting = Completer<void>();
      try {
        await waiting.future.timeout(timeout);
      } on TimeoutException {
        _waiting = null;
        throw const SmtpFailure(SmtpFailureKind.connection, detail: 'timeout');
      }
    }
    if (_replies.isEmpty) {
      throw const SmtpFailure(SmtpFailureKind.connection,
          detail: 'connection closed');
    }
    return _replies.removeAt(0);
  }

  Future<_SmtpReply> command(String line, Duration timeout) async {
    await write(ascii.encode('$line\r\n'), timeout);
    return reply(timeout);
  }

  Future<void> write(List<int> bytes, Duration timeout) async {
    if (_ended) {
      throw const SmtpFailure(SmtpFailureKind.connection,
          detail: 'connection closed');
    }
    try {
      _socket.add(bytes);
      await _socket.flush().timeout(timeout);
    } on SocketException catch (e) {
      throw SmtpFailure(SmtpFailureKind.connection, detail: e.message);
    } on TimeoutException {
      throw const SmtpFailure(SmtpFailureKind.connection, detail: 'timeout');
    }
  }

  /// يوقف القراءة قبل أن يتسلم التشفير المقبس نفسه.
  void detach() => _subscription.pause();

  void close() {
    // النتيجة حُسمت؛ ولا يُنتظر رد QUIT.
    if (!_ended && !_subscription.isPaused) {
      try {
        _socket.add(ascii.encode('QUIT\r\n'));
      } on StateError {
        // أُغلق المقبس في الأثناء.
      }
    }
    unawaited(_socket
        .close()
        .timeout(const Duration(seconds: 2))
        .catchError((Object _) {})
        .whenComplete(_socket.destroy));
  }
}