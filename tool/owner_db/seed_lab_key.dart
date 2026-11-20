// يضع مفتاح القاعدة الخام في ملف التخزين الآمن المعزول لنسخة work فقط:
//   <work>\support\secure_storage.json  (نص عادي — معمل فقط، انظر lib/core/config/data_dir_plugins.dart)
// تحت المفتاحين db_key_v2__picpos_unified.db و db_key_v2_shadow__picpos_unified.db (lib/services/db_key_names.dart)
// فيجد التطبيق المعزول (PICPOS_DATA_DIR=<work>) الفتحة الأساسية ويفتح القاعدة بلا شاشة حجب.
//
// الأمان: المفتاح يأتي من QA_SQLCIPHER_KEY فقط (recovery:<رمز> أو raw:<hex>)؛ لا يُطبع ولا يُسجَّل ولا يمرّ في سطر
// أوامر؛ يُتحقق أولاً أنه يفتح نسخة مؤقتة من القاعدة (وأن بصمته تطابق keyinfo) ثم تُكتب الفتحتان؛ يُحفظ ما عداهما
// في الملف دون مساس. عبارة pass: مرفوضة هنا (الفتحات خام 64 hex فقط).
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'owner_db_key.dart';

Future<void> main(List<String> args) async {
  exitCode = await _run(args);
}

Future<int> _run(List<String> args) async {
  final i = args.indexOf('--work');
  if (i < 0 || i + 1 >= args.length) {
    stderr.writeln('usage: --work <D:\\qa\\owner_db_copy\\<stamp>\\work>  (QA_SQLCIPHER_KEY=recovery:<code>|raw:<hex>)');
    return 1;
  }
  Directory? tmp;
  try {
    final work = Directory(args[i + 1]);
    final db = File('${work.path}${Platform.pathSeparator}picpos_unified.db');
    requireLabPath(db);
    if (!db.existsSync()) throw OwnerDbException('لا picpos_unified.db في ${work.path}', code: 3);
    final envKey = Platform.environment['QA_SQLCIPHER_KEY'] ?? '';
    if (envKey.trim().startsWith('pass:')) {
      throw const OwnerDbException('seed_lab_key يقبل raw: أو recovery: فقط (فتحات التخزين خام 64 hex)');
    }
    final candidates = await resolveKeyCandidates(envKey, db);
    final parent = db.absolute.parent.parent.path;
    tmp = Directory('$parent${Platform.pathSeparator}.seed_tmp_${DateTime.now().microsecondsSinceEpoch}')
      ..createSync(recursive: true);
    final copy = File('${tmp.path}${Platform.pathSeparator}picpos_unified.db');
    db.copySync(copy.path);
    for (final s in const ['-wal', '-shm']) {
      final f = File('${db.path}$s');
      if (f.existsSync()) f.copySync('${copy.path}$s');
    }
    final opened = await openOwnerDb(copy, candidates);
    final hex = opened.key.rawHex!;
    final fp = opened.key.fingerprint;
    await opened.close();

    final file = File('${work.path}${Platform.pathSeparator}support${Platform.pathSeparator}secure_storage.json');
    Map<String, Object?> existing = {};
    if (file.existsSync()) {
      try {
        final d = jsonDecode(file.readAsStringSync());
        if (d is Map) existing = Map<String, Object?>.from(d);
      } catch (_) {}
    }
    const name = 'picpos_unified.db';
    existing['db_key_v2__$name'] = hex;
    existing['db_key_v2_shadow__$name'] = hex;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(existing), flush: true);
    print('SEEDED: ${file.path}');
    print('  slots: db_key_v2__$name, db_key_v2_shadow__$name   key source=${opened.key.kind} fingerprint=$fp (key verified to open the DB copy)');
    print('  NOTE: the file holds the raw key in plaintext (lab only) — delete it when testing ends.');
    return 0;
  } on OwnerDbException catch (e) {
    stderr.writeln('رُفض التشغيل: ${e.message}');
    return e.code;
  } finally {
    if (tmp != null) {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}
