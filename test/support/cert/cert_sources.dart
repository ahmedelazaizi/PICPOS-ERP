// أداة الثوابت المالية (ت-1): فتح القواعد للقراءة فقط (sqlite3 / SQLCipher / PostgreSQL). Dart خالص بلا Flutter.
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:postgres/postgres.dart' as pg;
import 'package:sqlite3/sqlite3.dart' as sq;

import '../../../tool/owner_db/owner_db_key.dart' show OpenedOwnerDb, openOwnerDb, resolveKeyCandidates;
import 'cert_db.dart';

/// تعذّر الفتح. الرسالة بلا أي سرّ.
class CertOpenException implements Exception {
  const CertOpenException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// يفتح **نسخة مؤقتة** من [path] (ومعها `-wal`) بـ`query_only`؛ الأصل لا يُفتح أصلاً، وتُحذف النسخة عند الإغلاق.
/// [key]: `raw:<64 hex>` أو `recovery:…` أو `pass:…` لملف SQLCipher، و`null` لملف غير مشفّر.
Future<CertDb> openCertSqlite(String path, {String? key}) async {
  final source = File(path);
  if (!source.existsSync()) throw CertOpenException('الملف غير موجود: $path');
  final dir = Directory.systemTemp.createTempSync('certify_');
  try {
    final copy = File('${dir.path}${Platform.pathSeparator}cert.db');
    source.copySync(copy.path);
    final wal = File('$path-wal');
    if (wal.existsSync()) wal.copySync('${copy.path}-wal');
    if (key != null) {
      final opened = await openOwnerDb(copy, await resolveKeyCandidates(key, source));
      return _CipherDb(opened, dir, path);
    }
    final db = sq.sqlite3.open(copy.path);
    try {
      db.execute('PRAGMA query_only = ON');
      db.select('SELECT COUNT(*) FROM sqlite_master');
    } catch (_) {
      db.close();
      throw CertOpenException('ليس قاعدة SQLite مقروءة (مشفّر؟ مرّر --key-file): $path');
    }
    return _PlainDb(db, dir, path);
  } catch (_) {
    _discard(dir);
    rethrow;
  }
}

void _discard(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on FileSystemException {
    stderr.writeln('تعذّر حذف النسخة المؤقتة: ${dir.path}');
  }
}

class _PlainDb implements CertDb {
  _PlainDb(this._db, this._dir, this._path);
  final sq.Database _db;
  final Directory _dir;
  final String _path;

  @override
  bool get isPostgres => false;
  @override
  String get label => 'sqlite $_path';
  @override
  Future<List<Map<String, Object?>>> select(String sql) async =>
      [for (final r in _db.select(sql)) Map<String, Object?>.from(r)];
  @override
  Future<void> close() async {
    _db.close();
    _discard(_dir);
  }
}

class _CipherDb implements CertDb {
  _CipherDb(this._db, this._dir, this._path);
  final OpenedOwnerDb _db;
  final Directory _dir;
  final String _path;

  @override
  bool get isPostgres => false;
  @override
  String get label => 'sqlcipher ${_db.cipherVersion} $_path';
  @override
  Future<List<Map<String, Object?>>> select(String sql) => _db.select(sql);
  @override
  Future<void> close() async {
    await _db.close();
    _discard(_dir);
  }
}

/// يفتح [dsn] داخل معاملة `READ ONLY` بلقطة واحدة لكل الاستعلامات؛ الكتابة يرفضها الخادم نفسه.
Future<CertDb> openCertPostgres(String dsn) async {
  final uri = Uri.tryParse(dsn);
  if (uri == null || !uri.scheme.startsWith('postgres') || uri.pathSegments.length != 1) {
    throw const CertOpenException('صيغة DSN: postgres://user:password@host:port/database');
  }
  final colon = uri.userInfo.indexOf(':');
  final user = Uri.decodeComponent(colon < 0 ? uri.userInfo : uri.userInfo.substring(0, colon));
  final password = colon < 0 ? null : Uri.decodeComponent(uri.userInfo.substring(colon + 1));
  final label = 'postgres ${uri.host}:${uri.hasPort ? uri.port : 5432}/${uri.pathSegments.single}';
  pg.Connection? conn;
  try {
    conn = await pg.Connection.open(
      pg.Endpoint(
        host: uri.host,
        port: uri.hasPort ? uri.port : 5432,
        database: uri.pathSegments.single,
        username: user,
        password: password,
      ),
      settings: pg.ConnectionSettings(
        sslMode: uri.queryParameters['sslmode'] == 'require' ? pg.SslMode.require : pg.SslMode.disable,
        applicationName: 'PicPos-Certify',
        queryTimeout: const Duration(minutes: 10),
      ),
    );
    await conn.execute('BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY');
    return _PgDb(conn, label);
  } catch (e) {
    await conn?.close();
    // نص الخطأ قد يعيد ما أُرسل: نوعه يكفي مع العنوان.
    throw CertOpenException('تعذّر الاتصال بـ$label (${e.runtimeType})');
  }
}

class _PgDb implements CertDb {
  _PgDb(this._conn, this.label);
  final pg.Connection _conn;

  @override
  final String label;
  @override
  bool get isPostgres => true;

  /// نقطة حفظ لكل استعلام: خطأٌ في واحد لا يُسقط المعاملة فيضيع ما بعده.
  @override
  Future<List<Map<String, Object?>>> select(String sql) async {
    await _conn.execute('SAVEPOINT cert');
    try {
      final rows = await _conn.execute(sql);
      return [for (final r in rows) r.toColumnMap()];
    } catch (_) {
      await _conn.execute('ROLLBACK TO SAVEPOINT cert');
      rethrow;
    } finally {
      await _conn.execute('RELEASE SAVEPOINT cert');
    }
  }

  @override
  Future<void> close() async {
    await _conn.execute('ROLLBACK');
    await _conn.close();
  }
}
