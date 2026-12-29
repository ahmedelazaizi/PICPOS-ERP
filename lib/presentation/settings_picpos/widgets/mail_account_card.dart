import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../data/database/sync_interceptor.dart';
import '../../../data/providers/providers.dart';
import '../../../services/mail/mime_message.dart';
import '../../../services/mail/smtp_account_store.dart';
import '../../../services/mail/smtp_client.dart';
import '../../../services/network_service.dart';
import '../../../services/secret_store.dart';

/// «حساب البريد»: يُضبط على الجهاز الرئيسي وحده، ويُحفظ في مخزن أسراره لا في
/// الإعدادات المتزامنة. كلمة المرور تُكتب ولا تُعرض.
class MailAccountCard extends ConsumerStatefulWidget {
  const MailAccountCard({
    super.key,
    this.store,
    this.client = const SmtpClient(),
    this.isHost,
  });

  final SmtpAccountStore? store;
  final SmtpClient client;

  /// `null` = من وضع الشبكة على هذا الجهاز.
  final bool? isHost;

  @override
  ConsumerState<MailAccountCard> createState() => _MailAccountCardState();
}

class _MailAccountCardState extends ConsumerState<MailAccountCard> {
  late final SmtpAccountStore _store =
      widget.store ?? SmtpAccountStore(SecureStorageSecretStore());
  late final bool _isHost = widget.isHost ??
      !(SyncInterceptor.isClientMode ||
          NetworkService.instance.isBranchScopedDevice);

  final _host = TextEditingController();
  final _port = TextEditingController(text: '587');
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _from = TextEditingController();
  final _fromName = TextEditingController();
  SmtpSecurity _security = SmtpSecurity.startTls;
  bool _saved = false;
  bool _busy = false;
  String? _message;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (_isHost) _load();
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _username, _password, _from, _fromName]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() => _guard(() async {
        final settings = await _store.settings();
        if (settings == null) return;
        _host.text = settings.host;
        _port.text = '${settings.port}';
        _username.text = settings.username;
        _from.text = settings.from.email;
        _fromName.text = settings.from.name ?? '';
        _security = settings.security;
        _saved = true;
      });

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
      _failed = false;
    });
    try {
      await action();
    } on SmtpPasswordRequired {
      _fail(tr('اكتب كلمة المرور: حساب جديد، أو تغيّر الخادم أو المستخدم'));
    } on FormatException {
      _fail(tr('عنوان المرسل أو اسمه غير صحيح'));
    } on SmtpFailure catch (failure) {
      _fail(switch (failure.kind) {
        SmtpFailureKind.connection => tr('تعذر الاتصال بالخادم'),
        SmtpFailureKind.untrustedServer => tr('شهادة الخادم غير موثوقة'),
        SmtpFailureKind.encryptionUnavailable => tr('الخادم لا يوفر STARTTLS'),
        SmtpFailureKind.credentialsRejected =>
          tr('اسم المستخدم أو كلمة المرور مرفوض. استعمل كلمة مرور التطبيقات إن لزم.'),
        SmtpFailureKind.loginMethodUnsupported =>
          tr('الخادم يشترط طريقة دخول غير مدعومة'),
        _ => tr('رفض الخادم الرسالة ({code})', {'code': failure.code ?? ''}),
      });
    } catch (error, stack) {
      AppLogger.instance.error('تعذر حفظ حساب البريد', error, stack);
      _fail(tr('تعذر حفظ حساب البريد'));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _fail(String text) {
    _message = text;
    _failed = true;
  }

  Future<bool> _write() async {
    final host = _host.text.trim(), username = _username.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (host.isEmpty ||
        username.isEmpty ||
        port == null ||
        port < 1 ||
        port > 65535) {
      _fail(tr('أكمل الخادم والمنفذ واسم المستخدم'));
      return false;
    }
    final name = _fromName.text.trim();
    await _store.save(
      SmtpAccountSettings(
        host: host,
        port: port,
        security: _security,
        username: username,
        from: MailAddress(
            _from.text.trim().isEmpty ? username : _from.text.trim(),
            name: name.isEmpty ? null : name),
      ),
      password: _password.text,
    );
    _password.clear();
    _saved = true;
    _log('$host:$port');
    return true;
  }

  /// بلا كلمة المرور.
  void _log(String value) {
    try {
      final user = ref.read(authProvider).user;
      ref.read(activityLoggerProvider).logSettingsChange(
          user?.id ?? 0, user?.displayName ?? '', tr('حساب البريد'),
          newValue: value);
    } catch (error, stack) {
      AppLogger.instance.error('تعذر تسجيل تغيير حساب البريد', error, stack);
    }
  }

  Future<void> _save() => _guard(() async {
        if (await _write()) _message = tr('حُفظ الحساب');
      });

  /// يحفظ ثم يرسل إلى عنوان المرسل نفسه.
  Future<void> _test() => _guard(() async {
        if (!await _write()) return;
        final account = (await _store.accountForSending())!;
        final results = await widget.client.send(
          account,
          MailMessage(
            from: account.from,
            to: [account.from],
            subject: tr('رسالة تجريبية'),
            text: tr('حساب البريد يعمل.'),
          ),
        );
        if (results.values.single.status == SmtpRecipientStatus.accepted) {
          _message = tr('أُرسلت الرسالة التجريبية إلى {address}',
              {'address': account.from.email});
        } else {
          _fail(tr('رفض الخادم الرسالة ({code})',
              {'code': results.values.single.code ?? ''}));
        }
      });

  Future<void> _delete() => _guard(() async {
        await _store.delete();
        for (final c in [_host, _username, _password, _from, _fromName]) {
          c.clear();
        }
        _saved = false;
        _log('-');
        _message = tr('حُذف الحساب');
      });

  @override
  Widget build(BuildContext context) {
    if (!_isHost) {
      return Text(tr('يُضبط حساب البريد من الجهاز الرئيسي نفسه'));
    }
    Widget field(String key, String label, TextEditingController controller,
            {bool obscure = false, String? hint}) =>
        SizedBox(
          width: 250,
          child: TextField(
            key: Key(key),
            controller: controller,
            obscureText: obscure,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
                labelText: label, hintText: hint, isDense: true),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // عنوان الحقل العائم فوق حده.
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            field('mail_host', tr('خادم الإرسال (SMTP)'), _host),
            field('mail_port', tr('المنفذ'), _port),
            field('mail_username', tr('اسم المستخدم'), _username),
            field('mail_password', tr('كلمة المرور'), _password,
                obscure: true,
                hint: _saved ? tr('محفوظة. اتركها فارغة لإبقائها') : null),
            field('mail_from', tr('عنوان المرسل'), _from),
            field('mail_from_name', tr('اسم المرسل'), _fromName),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            for (final (security, port, label) in const [
              (SmtpSecurity.startTls, '587', 'STARTTLS'),
              (SmtpSecurity.implicitTls, '465', 'TLS'),
            ])
              ChoiceChip(
                key: ValueKey('mail_security_${security.name}'),
                label: Text('$label ($port)'),
                selected: _security == security,
                onSelected: (_) => setState(() {
                  _security = security;
                  _port.text = port;
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('mail_save'),
              onPressed: _busy ? null : _save,
              icon: const Icon(PhosphorIconsBold.floppyDisk),
              label: Text(tr('حفظ')),
            ),
            OutlinedButton.icon(
              key: const Key('mail_test'),
              onPressed: _busy ? null : _test,
              icon: const Icon(PhosphorIconsBold.paperPlaneTilt),
              label: Text(tr('حفظ وإرسال رسالة تجريبية')),
            ),
            if (_saved)
              TextButton.icon(
                key: const Key('mail_delete'),
                onPressed: _busy ? null : _delete,
                icon: const Icon(PhosphorIconsBold.trash),
                label: Text(tr('حذف الحساب')),
              ),
          ],
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _message!,
              key: const Key('mail_message'),
              style: TextStyle(
                  color: _failed ? Theme.of(context).colorScheme.error : null),
            ),
          ),
      ],
    );
  }
}
