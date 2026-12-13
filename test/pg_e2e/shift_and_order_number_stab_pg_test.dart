// STAB-1 على PostgreSQL المؤقت: D1 (دوران order_number + طلبان متزامنان باتصالين)
// وD2 (توقّع نقدية الوردية عند الحدّ) — السيناريوهات نفسها التي على SQLite.
//
// يعمل فقط بـ QA_STAB_PG=1: قاعدة جديدة `picpos_stab_<طابع>` على
// 127.0.0.1:55432 (حاوية المشروع) تُنشأ وتُحذف هنا. كلمة المرور تُقرأ داخل
// العملية من docker-compose.yml ولا تُطبع ولا تُكتب.
@Tags(['qa'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:postgres/postgres.dart' as pg;

import '../integration/order_number_scenarios.dart';
import '../integration/shift_boundary_scenarios.dart';

const _host = '127.0.0.1';
const _port = 55432; // حاوية المشروع فقط — لا 5432/5433/55433 أبداً.

String _password() {
  final f = File(Platform.environment['QA_SOAK_COMPOSE'] ??
      r'D:\PICPOS-ERP\docker\docker-compose.yml');
  final m = RegExp(r'^\s*POSTGRES_PASSWORD:\s*(\S+)\s*$', multiLine: true)
      .firstMatch(f.readAsStringSync());
  if (m == null) throw StateError('POSTGRES_PASSWORD line not found');
  return m.group(1)!;
}

Future<pg.Connection> _admin(String database) => pg.Connection.open(
      pg.Endpoint(
          host: _host,
          port: _port,
          database: database,
          username: 'picpos',
          password: _password()),
      settings: const pg.ConnectionSettings(
          sslMode: pg.SslMode.disable,
          applicationName: 'PicPos-STAB1-admin',
          queryTimeout: Duration(seconds: 60)),
    );

AppDatabase _openDb(String name) => AppDatabase.withExecutor(
      openPostgresConnection(PostgresConfig(
          host: _host,
          port: _port,
          database: name,
          username: 'picpos',
          password: _password())),
      isPostgres: true,
    );

void main() {
  final enabled = Platform.environment['QA_STAB_PG'] == '1';
  final skip = enabled ? false : 'QA_STAB_PG=1 (قاعدة picpos_stab_<طابع> مؤقتة)';
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final name = 'picpos_stab_${now.year}${two(now.month)}${two(now.day)}_'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  var created = false;

  Future<AppDatabase> fresh() async {
    final c = await _admin(name);
    try {
      await c.execute('DROP SCHEMA public CASCADE');
      await c.execute('CREATE SCHEMA public');
    } finally {
      await c.close();
    }
    final db = _openDb(name);
    await db.customSelect('SELECT 1').get();
    expect(db.isPostgres, isTrue);
    return db;
  }

  setUpAll(() async {
    if (!enabled) return;
    if (!RegExp(r'^picpos_stab_\d{8}_\d{6}$').hasMatch(name)) {
      throw StateError('bad name');
    }
    final c = await _admin('postgres');
    try {
      await c.execute('CREATE DATABASE $name');
      created = true;
    } finally {
      await c.close();
    }
  });

  tearDownAll(() async {
    if (!created) return;
    final c = await _admin('postgres');
    try {
      await c.execute('DROP DATABASE IF EXISTS $name WITH (FORCE)');
    } finally {
      await c.close();
    }
  });

  group('D1 order_number على PG', skip: skip, () {
    defineOrderNumberScenarios(fresh, openSecond: () async => _openDb(name));
  });
  group('D2 حدّ الوردية على PG', skip: skip, () {
    defineShiftBoundaryScenarios(fresh);
  });
}
