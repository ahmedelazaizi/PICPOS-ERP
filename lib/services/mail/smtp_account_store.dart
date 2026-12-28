import 'dart:convert';

import '../secret_store.dart';
import 'mime_message.dart';
import 'smtp_client.dart';

/// ما يُعرض من حساب البريد. كلمة المرور لا تخرج من المخزن إلى الواجهة.
class SmtpAccountSettings {
  const SmtpAccountSettings({
    required this.host,
    required this.port,
    required this.security,
    required this.username,
    required this.from,
  });

  final String host;
  final int port;
  final SmtpSecurity security;
  final String username;
  final MailAddress from;
}

/// يلزم إدخال كلمة المرور: حساب جديد، أو تغيّر الخادم أو المستخدم.
class SmtpPasswordRequired implements Exception {
  const SmtpPasswordRequired();

  @override
  String toString() => 'SmtpPasswordRequired';
}

/// حساب بريد المنشأة في مخزن أسرار الجهاز الرئيسي، إدخال واحد كامل.
///
/// لا يدخل جدول `settings`: ذلك الجدول يُرسل إلى الأجهزة ويُقرأ من الويب.
class SmtpAccountStore {
  const SmtpAccountStore(this._secrets);

  final SecretStore _secrets;

  static const String _key = 'mail_smtp_account';

  /// للعرض: كل شيء عدا كلمة المرور. `null` = لا حساب.
  Future<SmtpAccountSettings?> settings() async {
    final account = await accountForSending();
    return account == null
        ? null
        : SmtpAccountSettings(
            host: account.host,
            port: account.port,
            security: account.security,
            username: account.username,
            from: account.from,
          );
  }

  /// للإرسال وحده.
  Future<SmtpAccount?> accountForSending() async {
    final stored = await _secrets.read(_key);
    if (stored == null) return null;
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(stored) as Map<String, dynamic>;
    } on FormatException {
      // نص الاستثناء يحمل المحتوى، وفيه كلمة المرور: لا يُمرَّر.
      return null;
    }
    return SmtpAccount(
      host: json['host'] as String,
      port: json['port'] as int,
      security: SmtpSecurity.values.byName(json['security'] as String),
      username: json['username'] as String,
      password: json['password'] as String,
      from: MailAddress(json['from'] as String,
          name: json['fromName'] as String?),
    );
  }

  /// [password] الفارغة تُبقي المحفوظة، بشرط الخادم والمستخدم نفسيهما: وإلا
  /// أرسل تغيير اسم الخادم كلمة المرور القديمة إلى خادم آخر.
  Future<void> save(SmtpAccountSettings settings, {String? password}) async {
    var secret = password;
    if (secret == null || secret.isEmpty) {
      final current = await accountForSending();
      if (current == null ||
          current.host != settings.host ||
          current.port != settings.port ||
          current.username != settings.username) {
        throw const SmtpPasswordRequired();
      }
      secret = current.password;
    }
    await _secrets.write(
      _key,
      jsonEncode({
        'host': settings.host,
        'port': settings.port,
        'security': settings.security.name,
        'username': settings.username,
        'password': secret,
        'from': settings.from.email,
        'fromName': settings.from.name,
      }),
    );
  }

  Future<void> delete() => _secrets.delete(_key);
}