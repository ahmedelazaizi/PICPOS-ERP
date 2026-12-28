// فحص الثوابت المالية والمحاسبية C01–C24 على قاعدة حقيقية، قراءة فقط (ت-1، D:\qa\certification\plan.md القسم 2).
//
//   dart run tool/qa/certify_db.dart --sqlite <file.db> [--key-file <file>] [--out <run.json>]
//   dart run tool/qa/certify_db.dart --pg [ENV_NAME] [--out <run.json>]          (DSN من البيئة: CERT_PG_DSN)
//   dart run tool/qa/certify_db.dart --compare main.json branch1.json branch2.json                      (C18)
//   dart run tool/qa/certify_db.dart --same before.json after.json                                      (C24)
//
// خيارات: --allow <file> (سطر لكل استثناء: `المفتاح | السبب`)، --only C04,C09، --examples N، --snapshot (يلزم C24).
// ملف مشفّر: المفتاح من ملف لا من سطر الأمر، والمحرك SQLCipher عبر tool/qa/with_sqlcipher.ps1.
// رمز الخروج: 0 لا مخالفة، 1 مخالفة، 2 تعذّر الفحص كله أو بعضه. ما لم يُفحص لا يُحسب ناجحاً.
import 'dart:convert';
import 'dart:io';

import '../../test/support/cert/cert_check.dart';
import '../../test/support/cert/cert_compare.dart';
import '../../test/support/cert/cert_db.dart';
import '../../test/support/cert/cert_sources.dart';
import '../owner_db/owner_db_key.dart' show OwnerDbException;

const _usage = 'usage: certify_db.dart (--sqlite <file> [--key-file <file>] | --pg [ENV_NAME])\n'
    '         [--out <json>] [--allow <file>] [--only C04,C09] [--examples N] [--snapshot]\n'
    '       certify_db.dart --compare <main.json> <branch.json>...\n'
    '       certify_db.dart --same <before.json> <after.json>';

Future<void> main(List<String> args) async {
  exitCode = await runCertify(args, out: stdout.writeln, environment: Platform.environment);
}

/// منفصلة عن [main] ليستدعيها الاختبار الذاتي دون عملية ثانية.
Future<int> runCertify(
  List<String> args, {
  required void Function(String line) out,
  required Map<String, String> environment,
}) async {
  try {
    if (args.isNotEmpty && args.first == '--compare' && args.length >= 3) {
      return _printComparison(out, [
        for (final branch in args.skip(2))
          ...compareDevice(_section(args[1], 'documents'), _section(branch, 'documents'), device: _name(branch)),
      ], 'C18: كل مستند على الفرعي موجود مرة واحدة على الرئيسي بالإجمالي والضريبة نفسيهما');
    }
    if (args.isNotEmpty && args.first == '--same' && args.length == 3) {
      return _printComparison(out, compareSnapshots(_section(args[1], 'snapshot'), _section(args[2], 'snapshot')),
          'C24: لا جدول تغيّر');
    }
    return await _certifyOne(_Options.parse(args), out, environment);
  } on _UsageException catch (e) {
    out('${e.message}\n$_usage');
  } on CertOpenException catch (e) {
    out('تعذّر الفحص: $e');
  } on OwnerDbException catch (e) {
    out('تعذّر الفحص: ${e.message}');
  } on FormatException catch (e) {
    out('تعذّر الفحص: ${e.message}');
  } on FileSystemException catch (e) {
    out('تعذّر الفحص: ${e.message} ${e.path ?? ''}');
  }
  return 2;
}

Future<int> _certifyOne(_Options o, void Function(String) out, Map<String, String> environment) async {
  final allow = o.allow;
  final waivers = allow == null ? const <String, String>{} : parseWaivers(File(allow).readAsStringSync());
  final db = await _open(o, environment);
  try {
    final report = await certifyReport(db, waivers: waivers, only: o.only);
    out(report.render(examples: o.examples));
    final path = o.out;
    if (path != null) {
      final json = {
        ...report.toJson(),
        'documents': await exportDocuments(db),
        if (o.snapshot) 'snapshot': await takeSnapshot(db),
      };
      File(path)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(json));
      out('كُتب: $path');
    }
    return report.exitCode;
  } finally {
    await db.close();
  }
}

Future<CertDb> _open(_Options o, Map<String, String> environment) async {
  final sqlite = o.sqlite;
  if (sqlite != null) {
    final keyFile = o.keyFile;
    if (keyFile == null) return openCertSqlite(sqlite);
    final key = File(keyFile).readAsStringSync().trim();
    return openCertSqlite(sqlite, key: RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(key) ? 'raw:$key' : key);
  }
  final dsn = environment[o.pgVariable!] ?? '';
  if (dsn.isEmpty) throw CertOpenException('متغير البيئة ${o.pgVariable} غير مضبوط');
  return openCertPostgres(dsn);
}

int _printComparison(void Function(String) out, List<CertViolation> violations, String passed) {
  if (violations.isEmpty) {
    out('ناجح  $passed');
    return 0;
  }
  for (final v in violations) {
    out('مخالف  ${v.title}: $v');
  }
  return 1;
}

Map<String, Object?> _section(String path, String key) {
  final json = jsonDecode(File(path).readAsStringSync());
  final section = json is Map ? json[key] : null;
  if (section is! Map) throw FormatException('$path بلا قسم «$key»');
  return section.cast<String, Object?>();
}

String _name(String path) => path.split(RegExp(r'[\\/]')).last.replaceAll('.json', '');

class _UsageException implements Exception {
  const _UsageException(this.message);
  final String message;
}

class _Options {
  String? sqlite, keyFile, pgVariable, out, allow;
  Set<String>? only;
  int examples = 10;
  bool snapshot = false;

  static _Options parse(List<String> args) {
    final o = _Options();
    for (var i = 0; i < args.length; i++) {
      final name = args[i];
      String value() {
        if (i + 1 >= args.length || args[i + 1].startsWith('--')) throw _UsageException('$name بلا قيمة');
        return args[++i];
      }

      switch (name) {
        case '--sqlite':
          o.sqlite = value();
        case '--key-file':
          o.keyFile = value();
        case '--pg':
          o.pgVariable = i + 1 < args.length && !args[i + 1].startsWith('--') ? args[++i] : 'CERT_PG_DSN';
          // سطر الأمر يظهر في قائمة العمليات وفي السجلات: الاتصال من البيئة وحدها.
          if (o.pgVariable!.contains(':')) throw const _UsageException('--pg يأخذ اسم متغير بيئة لا DSN');
        case '--out':
          o.out = value();
        case '--allow':
          o.allow = value();
        case '--only':
          o.only = value().split(',').map((s) => s.trim()).toSet();
        case '--examples':
          o.examples = int.tryParse(value()) ?? 10;
        case '--snapshot':
          o.snapshot = true;
        default:
          throw _UsageException('خيار غير معروف: $name');
      }
    }
    if ((o.sqlite == null) == (o.pgVariable == null)) {
      throw const _UsageException('حدّد قاعدة واحدة: --sqlite أو --pg');
    }
    return o;
  }
}
