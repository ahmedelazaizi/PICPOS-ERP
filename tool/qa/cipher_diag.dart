// cipher_diag.dart â€” ØªØ´Ø®ÙŠØµ ÙØ­Øµ `cipher_integrity_check` Ø³ÙŠØ¦ Ø¨Ø¹Ø¯ Ø§Ù„Ù‚ØªÙ„ (Ø¬ÙˆÙ„Ø© 3).
//
//   $env:QA_DIAG_DB='D:\...\snap\s_0011.db'   # Ù„Ù‚Ø·Ø© Ø·Ø¨Ù‚ Ø§Ù„Ø£ØµÙ„ (db + -wal) Ø£Ø®Ø°Ù‡Ø§ run_kill_loop.ps1 -KeepSnapshots
//   $env:QA_SQLCIPHER_KEY=...                 # Ù†ÙØ³ Ù…ÙØªØ§Ø­ Ø§Ù„ØªØ´ØºÙŠÙ„
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test tool/qa/cipher_diag.dart --no-pub -r expanded
//
// ÙŠØ¹Ù…Ù„ Ø¹Ù„Ù‰ **Ù†Ø³Ø®Ø© Ø¹Ù…Ù„** Ù…Ù† Ø§Ù„Ù„Ù‚Ø·Ø© (Ù„Ø§ ÙŠÙ…Ø³Ù‘Ù‡Ø§): ÙŠØ·Ø¨Ø¹ (1) Ù†ØªÙŠØ¬Ø© cipher_integrity_check ÙƒÙ…Ø§ Ù‡ÙŠ (Ù…Ø¹ WAL)ØŒ
// (2) integrity_checkØŒ (3) Ù†ØªÙŠØ¬Ø© wal_checkpoint(TRUNCATE)ØŒ (4) cipher_integrity_check Ø¨Ø¹Ø¯ Ø§Ù„ØªÙØ±ÙŠØºØŒ
// (5) integrity_check Ø¨Ø¹Ø¯Ù‡. ÙŠÙ…ÙŠÙ‘Ø² Â«ØªÙ„ÙØ§Ù‹ Ø­Ù‚ÙŠÙ‚ÙŠØ§Ù‹Â» (ÙŠØ¨Ù‚Ù‰ Ø¨Ø¹Ø¯ Ø§Ù„ØªÙØ±ÙŠØº) Ø¹Ù† Â«ØµÙØ­Ø§Øª Ù„Ù… ØªÙÙØ±ÙŽÙ‘Øº Ù…Ù† Ø§Ù„Ù€WALÂ».
// ignore_for_file: avoid_dynamic_calls, avoid_print
@Tags(['qa', 'load'])
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bulk_support.dart';

class _V extends QueryExecutorUser {
  int version = 0;
  @override
  int get schemaVersion => version;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

void main() {
  test('cipher_diag', timeout: Timeout.none, () async {
    final src = Platform.environment['QA_DIAG_DB'];
    if (src == null || src.isEmpty) {
      markTestSkipped('QA_DIAG_DB ØºÙŠØ± Ù…Ø¶Ø¨ÙˆØ·');
      return;
    }
    final work = '${Directory.systemTemp.path}${Platform.pathSeparator}cipher_diag_work.db';
    for (final s in ['', '-wal', '-shm']) {
      try {
        File('$work$s').deleteSync();
      } catch (_) {}
    }
    File(src).copySync(work);
    if (File('$src-wal').existsSync()) File('$src-wal').copySync('$work-wal');
    print('[diag] src=$src bytes=${File(src).lengthSync()} wal=${File('$src-wal').existsSync() ? File('$src-wal').lengthSync() : 0}');
    final v = _V();
    final exec = NativeDatabase(File(work), setup: (raw) {
      applyQaKey(raw);
      raw.execute('PRAGMA busy_timeout = 60000;');
      v.version = (raw.select('PRAGMA user_version;').first.values.first as num).toInt();
    });
    await exec.ensureOpen(v);
    Future<List<String>> rows(String sql) async =>
        [for (final r in await exec.runSelect(sql, const [])) r.values.map((e) => '$e').join(',')];
    final filePages = File(work).lengthSync() ~/ 4096;
    print('[diag] 0 file_pages(4096)=$filePages page_count=${await rows('PRAGMA page_count;')} freelist=${await rows('PRAGMA freelist_count;')}');
    final c1 = await rows('PRAGMA cipher_integrity_check;');
    print('[diag] 1 cipher_integrity_check (with WAL, before checkpoint): ${c1.length} rows; first: ${c1.take(40).join(' | ')}');
    final i1 = await rows('PRAGMA integrity_check;');
    print('[diag] 2 integrity_check: ${i1.take(3).join(' | ')}');
    final ck = await rows('PRAGMA wal_checkpoint(TRUNCATE);');
    print('[diag] 3 wal_checkpoint(TRUNCATE): $ck');
    final c2 = await rows('PRAGMA cipher_integrity_check;');
    print('[diag] 4 cipher_integrity_check (after checkpoint): ${c2.length} rows; first: ${c2.take(40).join(' | ')}');
    final i2 = await rows('PRAGMA integrity_check;');
    print('[diag] 5 integrity_check after: ${i2.take(3).join(' | ')}');
    print('[diag] 6 after: file_pages=${File(work).lengthSync() ~/ 4096} page_count=${await rows('PRAGMA page_count;')}');
    await exec.close();
  });
}

