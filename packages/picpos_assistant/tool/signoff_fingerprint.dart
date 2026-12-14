// يطبع بصمة النص القانونية (title + body + steps) لبطاقة أو أكثر من
// assets/assistant/kb.json، مع سطر السجل الجاهز للصق في
// packages/picpos_assistant/signoff/signoffs.json بعد توقيع المحاسب.
//
// للقراءة فقط: لا يكتب أي ملف ولا يعدّل السجل (يطبع إلى stdout). شغّله بعد
// تعديل نص البطاقة وإعادة توليد kb.json (dart run tool/gen_assistant_kb.dart):
//
//   dart run packages/picpos_assistant/tool/signoff_fingerprint.dart <id>...
//   dart run packages/picpos_assistant/tool/signoff_fingerprint.dart --all-high
//
// `--all-high`: يطبع بصمات كل البطاقات risk=high (مثلاً لمراجعة ما ينتظر توقيعاً).
import 'dart:convert';
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';

void main(List<String> args) {
  final kb = [
    'assets/assistant/kb.json',
    '../../assets/assistant/kb.json',
  ].map(File.new).where((f) => f.existsSync()).firstOrNull;
  if (kb == null) {
    stderr.writeln('kb.json not found (run from the repository root)');
    exit(2);
  }
  final index = KbIndex.parse(utf8.decode(kb.readAsBytesSync()));
  final ids = args.contains('--all-high')
      ? [
          for (final c in index.cards)
            if (c.risk == KbRisk.high) c.id,
        ]
      : args.where((a) => !a.startsWith('--')).toList();
  if (ids.isEmpty) {
    stderr.writeln('usage: signoff_fingerprint.dart <card id>... | --all-high');
    exit(2);
  }
  var bad = false;
  for (final id in ids) {
    final c = index.byId(id);
    if (c == null) {
      stderr.writeln('unknown card id: $id');
      bad = true;
      continue;
    }
    final sha = kbCardTextSha256(c);
    stdout.writeln('$id  $sha');
    stdout.writeln('  "$id": {"status": "signed", "text_sha256": "$sha", '
        '"signed_by": "$kSignoffAuthority", "signed_on": "YYYY-MM-DD", '
        '"doc_ref": "<مرجع الوثيقة>"}');
  }
  if (bad) exit(1);
}
