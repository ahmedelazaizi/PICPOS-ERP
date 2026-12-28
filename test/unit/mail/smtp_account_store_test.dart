import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/mail/mime_message.dart';
import 'package:picpos_erp/services/mail/smtp_account_store.dart';
import 'package:picpos_erp/services/mail/smtp_client.dart';
import 'package:picpos_erp/services/secret_store.dart';

void main() {
  SmtpAccountSettings settings({String host = 'mail.example.com', int port = 465}) =>
      SmtpAccountSettings(
        host: host,
        port: port,
        security: SmtpSecurity.implicitTls,
        username: 'shop@example.com',
        from: MailAddress('shop@example.com', name: 'متجر النور'),
      );

  late MemorySecretStore secrets;
  late SmtpAccountStore store;
  setUp(() {
    secrets = MemorySecretStore();
    store = SmtpAccountStore(secrets);
  });

  test('إدخال واحد كامل، والحساب يعود للإرسال كما حُفظ', () async {
    expect(await store.settings(), isNull);
    await store.save(settings(), password: 'pw-1');
    expect(secrets.values, hasLength(1));
    final account = (await store.accountForSending())!;
    expect(account.password, 'pw-1');
    expect(account.from.name, 'متجر النور');
    expect((await store.settings())!.host, 'mail.example.com');
    await store.delete();
    expect(await store.settings(), isNull);
  });

  test('الحفظ بلا كلمة مرور يبقيها للخادم نفسه، ويطلبها لغيره', () async {
    await expectLater(
        store.save(settings()), throwsA(isA<SmtpPasswordRequired>()));
    await store.save(settings(), password: 'pw-1');
    await store.save(settings());
    expect((await store.accountForSending())!.password, 'pw-1');
    for (final other in [settings(host: 'evil.example.com'), settings(port: 587)]) {
      await expectLater(
          store.save(other), throwsA(isA<SmtpPasswordRequired>()));
    }
    expect((await store.settings())!.host, 'mail.example.com');
  });

  test('محتوى تالف ← لا حساب، ولا استثناء يحمل كلمة المرور', () async {
    secrets.values['mail_smtp_account'] = '{"password":"pw-1",';
    expect(await store.accountForSending(), isNull);
  });
}