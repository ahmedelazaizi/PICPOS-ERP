import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/mail/mime_message.dart';
import 'package:picpos_erp/services/mail/smtp_client.dart';

MailMessage _message({
  String subject = 'تقرير',
  List<MailAttachment> attachments = const [],
}) =>
    MailMessage(
      from: MailAddress('shop@example.com', name: 'متجر النور'),
      to: [MailAddress('owner@example.com')],
      subject: subject,
      text: 'السلام عليكم\n.نقطة أول السطر',
      attachments: attachments,
      date: DateTime.utc(2026, 12, 7, 8, 5, 9),
    );

void main() {
  test('CR أو LF في عنوان أو اسم أو موضوع أو ملف ← مرفوض', () {
    for (final bad in [
      'a@b.com\r\nBcc: x@y.com',
      'a@b.com\r\nBcc:',
      'a@b.com\n',
      'a@b.com>\r\nRCPT TO:<x@y.com',
      'a b@c.com',
      'بريد@example.com',
      '',
    ]) {
      expect(() => MailAddress(bad), throwsFormatException, reason: bad);
    }
    expect(() => MailAddress('a@b.com', name: 'x\r\nBcc: y'),
        throwsFormatException);
    expect(() => _message(subject: 'x\nBcc: y'), throwsFormatException);
    expect(
        () => MailAttachment(
            fileName: 'a\r\n.pdf',
            mimeType: 'application/pdf',
            bytes: Uint8List(0)),
        throwsFormatException);
  });

  test('كل الأسطر ASCII، والمحتوى ≤76 حرفاً، والنهايات CRLF', () {
    final bytes = _message(
      subject: 'تقرير المبيعات التفصيلي لشهر كانون الأول ' * 5,
      attachments: [
        MailAttachment(
            fileName: 'x.pdf',
            mimeType: 'application/pdf',
            bytes: Uint8List(1000)),
      ],
    ).encode();
    expect(bytes.every((b) => b < 0x80), isTrue);
    final text = ascii.decode(bytes);
    expect(text.replaceAll('\r\n', ''), isNot(contains('\n')));
    expect(text.split('\r\n').map((l) => l.length).reduce((a, b) => a > b ? a : b),
        lessThanOrEqualTo(78));
    expect(text, contains('Date: Mon, 07 Dec 2026 08:05:09 +0000'));
  });

  test('كل كلمة مرمّزة في الموضوع نص UTF-8 سليم وحدها', () {
    const subject = 'تقرير المبيعات التفصيلي 📊 لفرع إربد من 2026-12-01';
    final text = ascii.decode(_message(subject: subject).encode());
    final header = RegExp(r'Subject: (.*(?:\r\n .*)*)').firstMatch(text)!;
    final words = RegExp(r'=\?UTF-8\?B\?([^?]*)\?=')
        .allMatches(header.group(1)!)
        .toList();
    expect(words.length, greaterThan(1));
    expect(
        words.map((w) => utf8.decode(base64.decode(w.group(1)!))).join(), subject);
    expect(words.every((w) => w.group(0)!.length <= 75), isTrue);
  });

  test('مضاعفة النقطة أول السطر وحدها، وإنهاء السطر الناقص', () {
    String stuffed(String s) => ascii.decode(dotStuffed(ascii.encode(s)));
    expect(stuffed('.\r\n..a\r\nb.c\r\n'), '..\r\n...a\r\nb.c\r\n');
    expect(stuffed('a\r\n.'), 'a\r\n..\r\n');
    expect(stuffed(''), '');
  });
}