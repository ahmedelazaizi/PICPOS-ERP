// المساعد الذكي (د-1): قاعدة المعرفة لا تتقادم ولا تكذب.
//  - المراسي: كل مرساة (ملف + رمز/نص) موجودة فعلاً في الكود؛ أي تغيير يزيل ما
//    تصفه بطاقة يُفشل هذا الاختبار.
//  - `assets/assistant/kb.json` وتقرير التغطية مطابقان لإعادة التوليد.
//  - المعرّفات فريدة ومستقرة (لقطة ملتزمة: الحذف يفشل، والإضافة تُلحَق بالقطة).
//  - لا اسم نموذج/أداة في أي بطاقة، ولا اعتماد على Flutter/قاعدة بيانات في الحزمة.
//
// الإصلاح عند فشل التطابق: dart run tool/gen_assistant_kb.dart
// (لا يُعدَّل kb.json يدوياً أبداً).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

import '../../tool/gen_assistant_kb.dart';

const String _idsSnapshot = 'test/structural/assistant_kb_ids.snapshot.txt';

String _lf(String s) => s.replaceAll('\r\n', '\n');
String _read(String rel) => _lf(utf8.decode(File(rel).readAsBytesSync()));

// الأسماء مكسورة إلى قطعتين عمداً كي لا يلتقط `identity_scrub_guard_test`
// نصّ هذا الاختبار نفسه (الحارس لا يستثني غير ملفه).
const List<List<String>> _forbiddenNameParts = <List<String>>[
  ['Fa', 'ble'], ['Op', 'us'], ['Son', 'net'], ['Cla', 'ude'],
  ['Anthr', 'opic'], ['Co', 'dex'], ['Zad', 'Loop'], ['Nemo', 'tron'],
  ['Lu', 'na'], ['Hai', 'ku'], ['Open', 'AI'], ['Gem', 'ini'], ['Gem', 'ma'],
  ['Qw', 'en'], ['Lla', 'ma'], ['Mist', 'ral'], ['Copi', 'lot'],
  ['Chat', 'GPT'], ['Ja', 'is'], ['AL', 'LaM'], ['Fa', 'nar'],
];

final RegExp _forbidden = RegExp(
  '\\b(${_forbiddenNameParts.map((p) => p.join()).join('|')})\\b|'
  '\\bGPT-?\\d',
  caseSensitive: false,
);

void main() {
  late KbIndex index;
  final cache = <String, String>{};
  String file(String rel) => cache.putIfAbsent(rel, () => _read(rel));

  setUpAll(() {
    index = KbIndex.parse(_read(kKbPath));
  });

  test('the committed kb.json loads through the strict validator', () {
    expect(index.cards, isNotEmpty);
    expect(index.ofKind(KbKind.screen), isNotEmpty);
    expect(index.ofKind(KbKind.permission).length,
        PermissionRegistry.all.length);
  });

  group('committed outputs equal a regeneration', () {
    final generated = buildAssistantFiles();
    for (final e in generated.entries) {
      test('${e.key} is identical to the generator output', () {
        final f = File(e.key);
        expect(f.existsSync(), isTrue, reason: e.key);
        final committed = _lf(utf8.decode(f.readAsBytesSync()));
        if (committed != e.value) {
          final a = committed.split('\n');
          final b = e.value.split('\n');
          var i = 0;
          while (i < a.length && i < b.length && a[i] == b[i]) {
            i++;
          }
          fail('${e.key} differs at line ${i + 1}:\n'
              '  committed: ${i < a.length ? a[i] : '<eof>'}\n'
              '  generated: ${i < b.length ? b[i] : '<eof>'}\n'
              'Never edit it by hand: run `dart run tool/gen_assistant_kb.dart`.');
        }
      });
    }

    test('kb.json keeps LF endings only', () {
      final bytes = File(kKbPath).readAsBytesSync();
      for (var i = 0; i < bytes.length; i++) {
        if (bytes[i] == 0x0D) {
          expect(i + 1 < bytes.length && bytes[i + 1] == 0x0A, isTrue,
              reason: 'lone CR at byte $i');
        }
      }
    });
  });

  group('anchors exist in the code', () {
    test('every anchor of every card (file + symbol/value)', () {
      final missing = <String>[];
      for (final c in index.cards) {
        for (final a in c.anchors) {
          if (!File(a.file).existsSync()) {
            missing.add('${c.id}: file ${a.file} is gone');
            continue;
          }
          final text = file(a.file);
          final s = a.symbol;
          if (s != null &&
              !RegExp('(?<![A-Za-z0-9_])${RegExp.escape(s)}(?![A-Za-z0-9_])')
                  .hasMatch(text)) {
            missing.add('${c.id}: symbol "$s" not in ${a.file}');
          }
          final v = a.value;
          if (v != null && !text.contains(v)) {
            missing.add('${c.id}: value "$v" not in ${a.file}');
          }
        }
      }
      expect(missing, isEmpty,
          reason: 'A card describes code that changed. Update the card '
              '(packages/picpos_assistant/cards) or the generator:\n'
              '${missing.take(20).join('\n')}');
    });

    test('anchors never point at databases, logs or company data', () {
      final bad = RegExp(
          r'(\.db|\.sqlite3?|\.bak|^backups/|^logs/|\.csv|\.xlsx)$|^(backups|logs)/');
      for (final c in index.cards) {
        for (final a in c.anchors) {
          expect(bad.hasMatch(a.file), isFalse, reason: '${c.id}: ${a.file}');
        }
      }
    });
  });

  group('hand-written cards', () {
    final dir = Directory(kManualCardsDir);
    final files = dir.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.json')).toList();

    test('at least five exist and all are in kb.json as manual', () {
      expect(files.length, greaterThanOrEqualTo(5));
      for (final f in files) {
        final c = KbCard.fromJson(jsonDecode(_lf(utf8.decode(f.readAsBytesSync()))));
        expect(c.source, KbSource.manual, reason: f.path);
        // سجل الاعتماد (م-ح-46) يُضاف من signoffs.json لا من ملف البطاقة.
        final want = c.toJson();
        final s = index.byId(c.id)?.signoff;
        if (s != null) want['signoff'] = s.toJson();
        expect(index.byId(c.id)?.toJson(), want, reason: f.path);
      }
    });

    test('permissions referenced exist in the central registry', () {
      for (final c in index.cards.where((c) => c.source == KbSource.manual)) {
        final p = c.requiresPermission;
        if (p != null) {
          expect(PermissionRegistry.byLegacyCode(p), isNotNull, reason: c.id);
        }
      }
    });

    test('every «label» quoted is a real UI label or a known card title', () {
      final en = (jsonDecode(_read('assets/i18n/en.json')) as Map).keys.toSet();
      final known = <String>{
        for (final c in index.cards.where((c) => c.source == KbSource.generated))
          ...[c.title, c.body],
      };
      // نصوص وقّع عليها المحاسب حرفياً وفيها «اسم» ليس مفتاح ترجمة كاملاً: لا
      // يُعدَّل النص الموقَّع، فتُستثنى هنا صراحةً (بطاقة|عبارة -> ملف يحويها
      // أو null إن كانت مصطلحاً مفسَّراً لا اسم عنصر واجهة).
      const signedTerms = <String, String?>{
        'concept.minor_unit_balance|الباقي بالوحدات الصغرى':
            'lib/data/database/daos/accounting_dao_writes.dart',
        'concept.minor_unit_balance|الوحدة الصغرى': null,
        'msg.currency_change_blocked|مقفولة بعد تسجيل حركات مالية':
            'lib/presentation/settings_picpos/screens/general_settings_widgets_picpos.dart',
      };
      for (final e in signedTerms.entries) {
        final path = e.value;
        if (path != null) {
          expect(file(path), contains(e.key.split('|').last), reason: e.key);
        }
      }
      final bad = <String>[];
      for (final c in index.cards.where((c) => c.source == KbSource.manual)) {
        final texts = [c.title, c.body, ...c.steps];
        for (final t in texts) {
          for (final m in RegExp('«([^»]+)»').allMatches(t)) {
            final l = m.group(1)!;
            if (signedTerms.containsKey('${c.id}|$l')) continue;
            if (!en.contains(l) && !known.any((k) => k.contains(l))) {
              bad.add('${c.id}: «$l»');
            }
          }
        }
      }
      expect(bad, isEmpty, reason: 'UI labels must stay verbatim: $bad');
    });
  });

  group('deep-link actions (kb schema 2)', () {
    const catalog =
        'lib/presentation/reports_picpos/screens/reports_picpos_catalog_sales_inventory.dart';
    List<(KbCard, KbAction)> actions() => [
          for (final c in index.cards)
            if (c.action != null) (c, c.action!),
        ];

    test('the committed kb.json is schema 2 and carries both statement actions',
        () {
      expect(kbSchemaVersion, 2);
      expect(_read(kKbPath), contains('"kbSchemaVersion": 2,'));
      expect(
          actions().map((e) => e.$1.id),
          containsAll(
              ['report.customer_statement', 'report.supplier_statement']));
    });

    test('every reportId and category id exists in the reports catalog', () {
      final text = file(catalog);
      for (final (c, a) in actions()) {
        final id = a.reportId;
        if (id != null) {
          expect(text, contains("id: '$id'"), reason: '${c.id}: report $id');
        }
        final cat = a.reportCategoryId;
        if (cat != null) {
          expect(text, contains("id: '$cat'"), reason: '${c.id}: category $cat');
        }
      }
    });

    test('the report entry is anchored by the card (a stale id fails)', () {
      for (final (c, a) in actions()) {
        final id = a.reportId;
        if (id == null) continue;
        expect(
            c.anchors.any((x) => x.file == catalog && x.value == "id: '$id'"),
            isTrue,
            reason: '${c.id} must anchor the catalog entry id: \'$id\'');
      }
    });

    test('action permission is a registered legacy code', () {
      for (final (c, a) in actions()) {
        final p = a.requiresPermission;
        if (p != null) {
          expect(PermissionRegistry.byLegacyCode(p), isNotNull, reason: c.id);
        }
      }
    });

    test('a card with an action never guards it with a weaker permission', () {
      for (final (c, a) in actions()) {
        final p = a.requiresPermission;
        if (p != null && c.requiresPermission != null) {
          expect(c.requiresPermission, p, reason: c.id);
        }
      }
    });

    test('every accepted parameter is in the closed set', () {
      for (final (c, a) in actions()) {
        for (final x in a.accepts) {
          expect(kActionAccepts, contains(x), reason: c.id);
        }
      }
    });
  });

  group('ids are unique and stable', () {
    test('ids are unique and sorted', () {
      final ids = index.cards.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(ids, [...ids]..sort());
    });

    test('snapshot: no id removed or renamed; new ids are appended', () {
      final snap = _read(_idsSnapshot)
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList();
      final now = index.cards.map((c) => c.id).toSet();
      expect(snap.toSet().length, snap.length, reason: 'duplicate in snapshot');
      final removed = snap.where((i) => !now.contains(i)).toList();
      expect(removed, isEmpty,
          reason: 'Card ids are permanent: restore or keep an alias.');
      final added = now.difference(snap.toSet()).toList()..sort();
      expect(added, isEmpty,
          reason: 'New card ids must be added to $_idsSnapshot: $added');
    });
  });

  group('identity and data rules', () {
    test('no model/tool/team name in any card, card file or report', () {
      final hits = <String>[];
      final targets = [
        kKbPath,
        kCoveragePath,
        for (final f in Directory(kManualCardsDir).listSync().whereType<File>())
          f.path.replaceAll('\\', '/'),
      ];
      for (final t in targets) {
        final lines = _read(t).split('\n');
        for (var i = 0; i < lines.length; i++) {
          if (_forbidden.hasMatch(lines[i])) hits.add('$t:${i + 1}');
        }
      }
      expect(hits, isEmpty);
    });

    test('the package is pure Dart: no Flutter, database or dart:io', () {
      final lib = Directory('packages/picpos_assistant/lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final bad = RegExp(
          r"import\s+'(package:(flutter|drift|sqlite3|picpos_erp)|dart:(io|ui|html))");
      for (final f in lib) {
        expect(bad.hasMatch(_lf(utf8.decode(f.readAsBytesSync()))), isFalse,
            reason: f.path);
      }
      final pub = _read('packages/picpos_assistant/pubspec.yaml');
      expect(pub, isNot(contains('flutter:')));
      expect(pub, isNot(contains('drift')));
      expect(RegExp(r'^dependencies:', multiLine: true).hasMatch(pub), isFalse,
          reason: 'no runtime dependency at all');
    });

    test('a card has no field that could hold company data', () {
      // signoff (م-ح-46) حقل اعتماد اختياري لا بيانات شركة.
      final keys = index.cards.first.toJson().keys.toSet()..remove('signoff');
      expect(keys, {
        'id', 'kind', 'title', 'body', 'steps', 'keywords',
        'requiresPermission', 'screenRef', 'anchors', 'risk', 'phase',
        'source', 'scenarios',
      });
    });
  });

  test('the asset is registered once in pubspec.yaml', () {
    final pub = _read('pubspec.yaml');
    expect('    - assets/assistant/kb.json\n'.allMatches(pub).length, 1);
    expect(pub, contains('picpos_assistant:\n    path: packages/picpos_assistant'));
  });
}
