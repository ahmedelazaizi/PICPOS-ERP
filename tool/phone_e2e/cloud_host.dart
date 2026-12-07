// Sequential companion to serve_phone_test.dart; production cloud routes.
import 'dart:convert';
import 'dart:io';
import 'package:picpos_cloud/picpos_cloud.dart' as cloud;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:picpos_permissions/picpos_permissions.dart';

Future<void> main() async {
  final uri = Uri.parse(Platform.environment['PG_TEST_DSN'] ?? '');
  if (uri.host != '127.0.0.1' || uri.port != 55432 ||
      uri.pathSegments.length != 1 ||
      !RegExp(r'^picpos_qa_[a-z0-9_]+$').hasMatch(uri.pathSegments.single)) {
    throw StateError('Only 127.0.0.1:55432/picpos_qa_<suite> is permitted');
  }
  final dir = Directory(Platform.environment['PICPOS_DATA_DIR'] ?? '');
  if (!dir.absolute.path.startsWith(r'D:\qa\phone-tmp\')) {
    throw StateError('Temporary phone data directory required');
  }
  final db = await cloud.CloudDatabase.open(host: uri.host, port: uri.port,
      database: uri.pathSegments.single, username: 'picpos_test',
      password: 'picpos_test_only', schema: 'phone_cloud', maxConnections: 4);
  final services = await cloud.CloudServices.create(db: db,
      tokenSecret: 'phone-qa-token-secret-at-least-32-bytes',
      adminKey: 'phone-qa-admin-key-not-production');
  await cloud.seedDemo(db);
  final server = await shelf_io.serve(services.app.handler,
      InternetAddress.loopbackIPv4, 18080);
  Future<Map<String, dynamic>> call(String path, Map<String, Object?> body,
      {Map<String, String> headers = const {}}) async {
    final response = await services.app.handler(shelf.Request('POST',
        Uri.parse('http://127.0.0.1:18080$path'),
        headers: {'content-type': 'application/json', ...headers}, body: jsonEncode(body)));
    final text = await response.readAsString();
    if (![200, 201, 204].contains(response.statusCode)) {
      throw StateError('$path ${response.statusCode} $text');
    }
    return text.isEmpty ? {} : (jsonDecode(text) as Map).cast<String, dynamic>();
  }
  final link = await call('/admin/desktop-links',
      {'companyGlobalId': cloud.Demo.companyGid, 'name': 'Phone QA'},
      headers: {'x-admin-key': 'phone-qa-admin-key-not-production'});
  final desktop = {'authorization': 'Bearer ${link['linkSecret']}',
      'x-desktop-link': '${link['linkId']}'};
  // Public key fixture only: no invented signed dashboard snapshots.
  // Round 2: when tool/phone_e2e/build_snapshots_test.dart produced
  // snapshots.json (real AdminSnapshotBuilder output signed with a QA seed),
  // publish ITS public key and the signed snapshots; else the round-1 fixture key.
  final snapFile = File('${dir.path}/snapshots.json');
  final snap = snapFile.existsSync()
      ? (jsonDecode(snapFile.readAsStringSync()) as Map).cast<String, dynamic>()
      : null;
  final key = snap != null
      ? snap['publicKey'] as String
      : base64Encode(List<int>.generate(32, (i) => i));
  await call('/desktop/link/signing-key', {'publicKey': key, 'decimals': 3}, headers: desktop);
  if (snap != null) {
    final r = await call('/desktop/snapshots', {'items': snap['items']}, headers: desktop);
    stdout.writeln('SNAPSHOTS_PUBLISHED ${jsonEncode(r)}');
  }
  await call('/desktop/users', {'users': [{
    'globalId': 'phone-qa-admin', 'username': 'admin', 'displayName': 'Phone QA Admin',
    'locale': 'ar', 'mobileEnabled': true,
    'mobilePasswordHash': cloud.hashPin('PhoneAdmin#2026'),
    'permissions': [Perm.mobileAdminAccess, Perm.dashboardSalesToday, Perm.dashboardProfit,
      Perm.treasuryView, Perm.reportsView, Perm.reportsSales],
    'branchScope': <int>[], 'require2fa': false, 'version': 1,
  }]}, headers: desktop);
  Future<void> issue() async {
    final rep = await call('/admin/pairing-codes',
        {'companyGlobalId': cloud.Demo.companyGid, 'employeeGlobalId': cloud.Demo.rep1Gid},
        headers: {'x-admin-key': 'phone-qa-admin-key-not-production'});
    final admin = await call('/desktop/admin-pairing-codes',
        {'userGlobalId': 'phone-qa-admin'}, headers: desktop);
    File('${dir.path}/cloud.json').writeAsStringSync(jsonEncode({
      'url': 'http://127.0.0.1:18080', 'repCode': rep['code'],
      'adminCode': admin['code'], 'signingKey': key,
    }));
    stdout.writeln('PHONE_CLOUD_READY ${dir.path}/cloud.json');
  }
  try {
    await issue();
    final stop = File('${dir.path}/cloud-stop');
    final issueFile = File('${dir.path}/cloud-issue');
    final deadline = DateTime.now().add(const Duration(minutes: 45));
    while (!stop.existsSync() && DateTime.now().isBefore(deadline)) {
      if (issueFile.existsSync()) {
        issueFile.deleteSync();
        await issue();
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  } finally {
    await server.close(force: true);
    await db.close();
  }
}
