import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/mail/mime_message.dart';
import 'package:picpos_erp/services/mail/smtp_client.dart';

import '../../helpers/fake_smtp_server.dart';

const _password = 'سر-1234';
const _subject = 'تقرير المبيعات التفصيلي — فرع إربد';
const _fileName = 'تقرير المبيعات (كانون الأول) 2026-12.pdf';

void main() {
  late FakeSmtpServer server;

  Future<void> start(SmtpSecurity security) async {
    server = await FakeSmtpServer.start(
        implicitTls: security == SmtpSecurity.implicitTls);
    addTearDown(() => server.close());
  }

  SmtpAccount account(SmtpSecurity security, {String password = _password}) =>
      SmtpAccount(
        host: 'localhost',
        port: server.port,
        security: security,
        username: 'shop@example.com',
        password: password,
        from: MailAddress('shop@example.com', name: 'متجر النور'),
      );

  MailMessage message({
    List<String> to = const ['owner@example.com'],
    Uint8List? file,
  }) =>
      MailMessage(
        from: MailAddress('shop@example.com', name: 'متجر النور'),
        to: [for (final e in to) MailAddress(e)],
        subject: _subject,
        text: 'مرفق التقرير.\nالإجمالي 9,271.550 JOD',
        attachments: [
          if (file != null)
            MailAttachment(
                fileName: _fileName, mimeType: 'application/pdf', bytes: file),
        ],
      );

  Future<Map<String, SmtpRecipientResult>> send(
    SmtpSecurity security, {
    MailMessage? mail,
    String password = _password,
    bool trusted = true,
    Duration timeout = const Duration(seconds: 10),
  }) =>
      SmtpClient(
        timeout: timeout,
        deliveryTimeout: timeout,
        trust: trusted ? server.clientTrust : null,
      ).send(account(security, password: password), mail ?? message());

  Future<SmtpFailure> failure(Future<Object?> sending) async {
    try {
      await sending;
    } on SmtpFailure catch (e) {
      return e;
    }
    fail('لم يُرفض الإرسال');
  }

  bool sawLogin() => server.commands.any((c) =>
      c.line.startsWith('AUTH') ||
      c.line.contains(base64.encode(utf8.encode(_password))));

  for (final security in SmtpSecurity.values) {
    group(security.name, () {
      setUp(() => start(security));

      test('الموضوع واسم الملف والنص و5 ميغابايت تعود كما هي', () async {
        final random = Random(7);
        final file = Uint8List.fromList(
            [for (var i = 0; i < 5 * 1024 * 1024; i++) random.nextInt(256)]);
        final results = await send(security, mail: message(file: file));
        expect(results['owner@example.com']!.status,
            SmtpRecipientStatus.accepted);

        final mail = _parse(server.messages.single);
        expect(mail.subject, _subject);
        expect(mail.text, 'مرفق التقرير.\nالإجمالي 9,271.550 JOD');
        expect(mail.fileName, _fileName);
        expect(sha256.convert(mail.file!), sha256.convert(file));
        expect(
            server.commands
                .where((c) => c.line.startsWith('AUTH'))
                .every((c) => c.encrypted),
            isTrue);
      });

      test('شهادة غير موثوقة ← رفض بلا أي بايت دخول', () async {
        final error = await failure(send(security, trusted: false));
        expect(error.kind, SmtpFailureKind.untrustedServer);
        expect(error.isRetryable, isFalse);
        expect(sawLogin(), isFalse);
      });

      test('535 يوقف المحاولات، وكلمة المرور غائبة عن الخطأ', () async {
        final error = await failure(send(security, password: 'خاطئة-99'));
        expect(error.kind, SmtpFailureKind.credentialsRejected);
        expect(error.code, 535);
        expect(error.isRetryable, isFalse);
        expect(server.connections, 1);
        for (final text in ['$error', '${account(security)}']) {
          expect(text, isNot(contains('خاطئة-99')));
          expect(text, isNot(contains(_password)));
        }
      });

      test('AUTH LOGIN حين لا يعرض الخادم PLAIN', () async {
        server.capabilities = 'AUTH LOGIN';
        final results = await send(security);
        expect(results.values.single.status, SmtpRecipientStatus.accepted);
      });
    });
  }

  group('STARTTLS', () {
    setUp(() => start(SmtpSecurity.startTls));

    test('خادم بلا STARTTLS ← رفض بلا أي بايت دخول', () async {
      server.offersStartTls = false;
      final error = await failure(send(SmtpSecurity.startTls));
      expect(error.kind, SmtpFailureKind.encryptionUnavailable);
      expect(sawLogin(), isFalse);
      expect(server.messages, isEmpty);
    });

    test('ما أُلصق قبل التشفير يُهمل، ويُعاد EHLO بعده', () async {
      server.injectedAfterStartTls = '250 AUTH CRAM-INJECTED\r\n';
      final results = await send(SmtpSecurity.startTls);
      expect(results.values.single.status, SmtpRecipientStatus.accepted);
      expect([
        for (final c in server.commands)
          if (c.line.startsWith('EHLO')) c.encrypted,
      ], [false, true]);
    });
  });

  group('ردود الخادم', () {
    setUp(() => start(SmtpSecurity.implicitTls));

    test('مستلمان وواحد مرفوض: لكل منهما نتيجته', () async {
      server.recipientCodes = {'bad@example.com': 550, 'busy@example.com': 451};
      final results = await send(SmtpSecurity.implicitTls,
          mail: message(to: [
            'owner@example.com', 'bad@example.com', 'busy@example.com', //
          ]));
      expect({for (final e in results.entries) e.key: (e.value.status, e.value.code)}, {
        'owner@example.com': (SmtpRecipientStatus.accepted, 250),
        'bad@example.com': (SmtpRecipientStatus.rejected, 550),
        'busy@example.com': (SmtpRecipientStatus.deferred, 451),
      });
      expect(server.messages, hasLength(1));
    });

    test('كل المستلمين مرفوضون: لا يُرسل المحتوى', () async {
      server.recipientCodes = {'owner@example.com': 550};
      final results = await send(SmtpSecurity.implicitTls);
      expect(results.values.single.status, SmtpRecipientStatus.rejected);
      expect(server.commands.map((c) => c.line), isNot(contains('DATA')));
    });

    test('451 بعد المحتوى مؤقت، و554 نهائي', () async {
      server.contentCode = 451;
      expect((await send(SmtpSecurity.implicitTls)).values.single.status,
          SmtpRecipientStatus.deferred);
      server.contentCode = 554;
      expect((await send(SmtpSecurity.implicitTls)).values.single.status,
          SmtpRecipientStatus.rejected);
    });

    test('انقطاع بعد المحتوى وقبل الرد ← غير معروف، لا فشل يُعاد', () async {
      server.dropAfterContent = true;
      final results = await send(SmtpSecurity.implicitTls);
      expect(results.values.single.status, SmtpRecipientStatus.unknown);
      expect(server.messages, hasLength(1));
    });

    test('انقطاع قبل المحتوى ← فشل يُعاد', () async {
      server.dropAtData = true;
      final error = await failure(send(SmtpSecurity.implicitTls));
      expect(error.kind, SmtpFailureKind.connection);
      expect(error.isRetryable, isTrue);
    });

    test('454 عند الدخول مؤقت', () async {
      server.loginCode = 454;
      final error = await failure(send(SmtpSecurity.implicitTls));
      expect(error.kind, SmtpFailureKind.temporary);
      expect('$error', isNot(contains(_password)));
    });

    test('خادم بلا PLAIN ولا LOGIN ← سبب مستقل', () async {
      server.capabilities = 'AUTH XOAUTH2';
      final error = await failure(send(SmtpSecurity.implicitTls));
      expect(error.kind, SmtpFailureKind.loginMethodUnsupported);
      expect(sawLogin(), isFalse);
    });
  });

  test('خادم صامت ← انتهاء مهلة لا انتظار بلا نهاية', () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(silent.close);
    silent.listen((_) {});
    final error = await failure(
      const SmtpClient(timeout: Duration(milliseconds: 200)).send(
        SmtpAccount(
          host: 'localhost',
          port: silent.port,
          security: SmtpSecurity.startTls,
          username: 'u',
          password: 'p',
          from: MailAddress('a@b.com'),
        ),
        message(),
      ),
    );
    expect(error.kind, SmtpFailureKind.connection);
  });
}

typedef _Mail = ({String subject, String text, String? fileName, Uint8List? file});

/// يفك الرسالة كما يفكها برنامج البريد، بلا استعمال كود المُرسل.
_Mail _parse(Uint8List raw) {
  final source = ascii.decode(raw);
  final split = source.indexOf('\r\n\r\n');
  final headers = source.substring(0, split).replaceAll('\r\n ', ' ');
  String header(String name) =>
      RegExp('^$name: (.*)\$', multiLine: true).firstMatch(headers)!.group(1)!.trim();
  final subject = RegExp(r'=\?UTF-8\?B\?([^?]*)\?=')
      .allMatches(header('Subject'))
      .map((m) => utf8.decode(base64.decode(m.group(1)!)))
      .join();
  final boundary =
      RegExp('boundary="(.*)"').firstMatch(header('Content-Type'))!.group(1)!;
  final parts = source.substring(split).split('--$boundary');
  Uint8List body(String part) => base64.decode(
      part.substring(part.indexOf('\r\n\r\n')).replaceAll('\r\n', ''));
  final file = parts.length > 3 ? parts[2] : null;
  final name = file == null
      ? null
      : RegExp(r"filename\*=UTF-8''(\S+)").firstMatch(file)!.group(1)!;
  // الأقواس تعليق في MIME: برنامج البريد يقص الاسم عندها.
  if (name != null) {
    expect(name, matches(RegExp(r'^[A-Za-z0-9!#$&+.^_`{|}~%-]+$')));
  }
  return (
    subject: subject,
    text: utf8.decode(body(parts[1])),
    fileName: name == null ? null : Uri.decodeComponent(name),
    file: file == null ? null : body(file),
  );
}