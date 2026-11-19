// Opt-in round13 cloud bootstrap (copy of round12 with round13 DB/dir names). Production routes, no synthetic snapshots.
import 'dart:convert';
import 'dart:io';
import 'package:picpos_cloud/picpos_cloud.dart' as cloud;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

Future<void> main() async {
  final uri = Uri.parse(Platform.environment['PG_TEST_DSN'] ?? '');
  if (uri.host != '127.0.0.1' ||
      uri.port != 55432 ||
      uri.path != '/picpos_qa_phone13_admin') {
    throw StateError('Exact round13 isolated cloud database required');
  }
  final dir = Directory(r'D:\qa\phone-tmp\round13_admin_real');
  dir.createSync(recursive: true);
  final db = await cloud.CloudDatabase.open(
    host: uri.host,
    port: uri.port,
    database: 'picpos_qa_phone13_admin',
    username: 'picpos_test',
    password: 'picpos_test_only',
    schema: 'phone_cloud',
    maxConnections: 4,
  );
  final services = await cloud.CloudServices.create(
    db: db,
    tokenSecret: 'round13-qa-only-token-secret-32-bytes-long',
    adminKey: 'round13-qa-only-admin-key',
  );
  await cloud.seedDemo(db);
  final server = await shelf_io.serve(
    services.app.handler,
    InternetAddress.loopbackIPv4,
    18081,
  );
  try {
    final response = await services.app.handler(
      shelf.Request(
        'POST',
        Uri.parse('http://127.0.0.1:18081/admin/desktop-links'),
        headers: {
          'content-type': 'application/json',
          'x-admin-key': 'round13-qa-only-admin-key',
        },
        body: jsonEncode({
          'companyGlobalId': cloud.Demo.companyGid,
          'name': 'round13 real desktop QA',
        }),
      ),
    );
    if (response.statusCode != 201 && response.statusCode != 200) {
      throw StateError('Desktop link refused ${response.statusCode}');
    }
    final link = jsonDecode(await response.readAsString()) as Map;
    File('${dir.path}/bootstrap.json').writeAsStringSync(
      jsonEncode({
        'url': 'http://127.0.0.1:18081',
        'linkId': link['linkId'],
        'secret': link['linkSecret'],
      }),
    );
    stdout.writeln('ROUND13_CLOUD_READY');
    final deadline = DateTime.now().add(const Duration(minutes: 75));
    while (!File('${dir.path}/cloud-stop').existsSync() &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  } finally {
    await server.close(force: true);
    await db.close();
  }
}
