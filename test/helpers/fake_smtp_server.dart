import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:picpos_erp/services/lan_tls/x509_self_signed.dart';

/// خادم SMTP محلي للاختبار، بشهادة موقعة ذاتياً، وبسلوك يضبطه كل اختبار.
class FakeSmtpServer {
  FakeSmtpServer._(this._certificate);

  final SelfSignedCertificate _certificate;
  late final int port;
  late final Future<void> Function() close;

  String capabilities = 'AUTH PLAIN LOGIN';
  bool offersStartTls = true;

  /// نص يُلصق برد STARTTLS في الحزمة نفسها قبل التشفير.
  String injectedAfterStartTls = '';
  String password = 'سر-1234';
  int? loginCode;
  Map<String, int> recipientCodes = {};
  int contentCode = 250;

  /// يغلق الاتصال بعد استلام المحتوى كاملاً وقبل الرد.
  bool dropAfterContent = false;

  /// يغلق الاتصال عند `DATA`.
  bool dropAtData = false;

  /// كل أمر وصل، وهل وصل مشفراً.
  final List<({String line, bool encrypted})> commands = [];

  /// محتوى كل رسالة كما وصل، بعد فك مضاعفة النقطة.
  final List<Uint8List> messages = [];
  int connections = 0;

  SecurityContext get clientTrust => SecurityContext(withTrustedRoots: false)
    ..setTrustedCertificatesBytes(utf8.encode(_certificate.certificatePem));

  SecurityContext get _context => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(_certificate.certificatePem))
    ..usePrivateKeyBytes(utf8.encode(_certificate.privateKeyPem));

  static Future<FakeSmtpServer> start({required bool implicitTls}) async {
    final server = FakeSmtpServer._(generateSelfSignedCertificate());
    if (implicitTls) {
      final socket = await SecureServerSocket.bind(
          InternetAddress.loopbackIPv4, 0, server._context);
      socket.listen((s) => server._serve(s, encrypted: true),
          onError: (Object _) {});
      server
        ..port = socket.port
        ..close = (() async => socket.close());
    } else {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      socket.listen((s) => server._serve(s, encrypted: false));
      server
        ..port = socket.port
        ..close = (() async => socket.close());
    }
    return server;
  }

  void _serve(Socket socket, {required bool encrypted, bool greet = true}) {
    if (greet) connections++;
    socket.done.ignore();
    final buffer = <int>[];
    final content = BytesBuilder();
    var inContent = false;
    var loginStep = 0;
    late final StreamSubscription<Uint8List> subscription;
    void say(String text) => socket.add(utf8.encode('$text\r\n'));

    Future<void> upgrade() async {
      subscription.pause();
      try {
        final secure = await SecureSocket.secureServer(socket, _context);
        _serve(secure, encrypted: true, greet: false);
      } on TlsException {
        socket.destroy();
      } on SocketException {
        socket.destroy();
      }
    }

    void login(String secret) =>
        say(loginCode != null || secret != password
            // خادم يردد ما وصله: يجب ألا يظهر في خطأ العميل.
            ? '${loginCode ?? 535} rejected $secret'
            : '235 ok');

    void command(String line) {
      commands.add((line: line, encrypted: encrypted));
      if (loginStep == 1) {
        loginStep = 2;
        return say('334 UGFzc3dvcmQ6');
      }
      if (loginStep == 2) {
        loginStep = 0;
        return login(utf8.decode(base64.decode(line)));
      }
      final verb = line.split(RegExp('[ :]')).first.toUpperCase();
      switch (verb) {
        case 'EHLO':
          say('250-fake');
          if (!encrypted && offersStartTls) say('250-STARTTLS');
          if (capabilities.isNotEmpty) say('250-$capabilities');
          say('250 SIZE 20000000');
        case 'STARTTLS':
          socket.add(utf8.encode('220 go\r\n$injectedAfterStartTls'));
          unawaited(upgrade());
        case 'AUTH' when line.startsWith('AUTH PLAIN '):
          login(utf8.decode(base64.decode(line.substring(11))).split('\u0000').last);
        case 'AUTH':
          loginStep = 1;
          say('334 VXNlcm5hbWU6');
        case 'RCPT':
          final email = RegExp('<(.*)>').firstMatch(line)!.group(1)!;
          say('${recipientCodes[email] ?? 250} recipient');
        case 'DATA' when dropAtData:
          socket.destroy();
        case 'DATA':
          inContent = true;
          say('354 send');
        case 'QUIT':
          say('221 bye');
          unawaited(socket.close());
        default:
          say('250 ok');
      }
    }

    void received(String line, List<int> raw) {
      if (!inContent) return command(line);
      if (line == '.') {
        inContent = false;
        messages.add(content.takeBytes());
        if (dropAfterContent) return socket.destroy();
        return say('$contentCode done');
      }
      content.add(line.startsWith('.') ? raw.sublist(1) : raw);
    }

    subscription = socket.listen((data) {
      for (final byte in data) {
        buffer.add(byte);
        if (byte == 0x0a) {
          final raw = [...buffer];
          buffer.clear();
          received(latin1.decode(raw).trimRight(), raw);
        }
      }
    }, onError: (Object _) {}, onDone: socket.destroy);
    if (greet) say('220 fake ready');
  }
}