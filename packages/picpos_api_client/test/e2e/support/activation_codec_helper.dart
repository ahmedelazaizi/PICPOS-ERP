// عملية مساعدة لاختبار التفعيل بالرمز بين الطرفين (server/test/e2e/activation_code_e2e_test.dart).
//
// خادم السحابة لا يعتمد على حزمة picpos_api_client (ولا على cryptography)، لذا يشغّل
// الاختبار هذا الملف بـ `dart --packages=<حزمة العميل>/.dart_tool/package_config.json`
// فتعمل دوال الحزمة الحقيقية نفسها (generate/canonical/format/hashMobilePassword) دون
// نسخ أي منطق إلى الاختبار.
//
// بروتوكول: سطر JSON واحد لكل طلب على stdin، سطر JSON واحد لكل ردّ على stdout.
//   {"op":"generate"}                       -> {"value":"<16 حرفاً>"}
//   {"op":"canonical","input":"..."}        -> {"value":"..."} أو {"error":"bad_length|bad_char"}
//   {"op":"format","input":"..."}           -> {"value":"XXXX-XXXX-XXXX-XXXX"}
//   {"op":"hash","input":"...","iterations":N?} -> {"value":"pbkdf2$..."}
// لا يطبع الرموز إلى أي مكان آخر.
import 'dart:convert';
import 'dart:io';

import 'package:picpos_api_client/picpos_api_client.dart';

Future<void> main() async {
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.trim().isEmpty) continue;
    final Map<String, Object?> out;
    try {
      final req = (jsonDecode(line) as Map).cast<String, Object?>();
      final input = req['input'] as String? ?? '';
      switch (req['op']) {
        case 'generate':
          out = {'value': generateActivationCode()};
        case 'canonical':
          out = {'value': canonicalActivationCode(input)};
        case 'format':
          out = {'value': formatActivationCode(input)};
        case 'hash':
          final it = req['iterations'] as int?;
          out = {'value': await hashMobilePassword(input, iterations: it ?? kMobilePasswordIterations)};
        default:
          out = {'error': 'unknown_op'};
      }
    } on ActivationCodeException catch (e) {
      stdout.writeln(jsonEncode({'error': e.reason}));
      continue;
    }
    stdout.writeln(jsonEncode(out));
  }
}
