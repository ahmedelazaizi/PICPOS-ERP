import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// كلُّ مجلّدٍ تحت `assets/invoice_templates/ready/` فيه تصاميمُ لا بدّ أن
/// يُسجَّل في `pubspec.yaml`؛ وإلا لا يحزمه Flutter فيفشل المعرض في التطبيق
/// المثبَّت («Unable to load asset») بينما تنجح الاختباراتُ التي تقرأ القرص.
void main() {
  test('every ready-template folder with JSON files is a registered asset', () {
    final readyDir = Directory('assets/invoice_templates/ready');
    final folders = readyDir
        .listSync()
        .whereType<Directory>()
        .where((d) => d
            .listSync()
            .whereType<File>()
            .any((f) => f.path.endsWith('.json')))
        .map((d) => d.path.replaceAll('\\', '/').split('/').last)
        .toList();
    expect(folders, isNotEmpty);

    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final folder in folders) {
      expect(
        pubspec.contains('- assets/invoice_templates/ready/$folder/'),
        isTrue,
        reason: 'مجلّد $folder غير مسجَّل في pubspec.yaml',
      );
    }
    expect(pubspec.contains('- assets/invoice_templates/ready/index.json'),
        isTrue);
  });

  test('every design file named by the catalog index exists on disk', () {
    final index = File('assets/invoice_templates/ready/index.json')
        .readAsStringSync();
    final files = RegExp(r'"file"\s*:\s*"([^"]+)"')
        .allMatches(index)
        .map((m) => m.group(1)!)
        .toList();
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(File('assets/invoice_templates/$f').existsSync(), isTrue,
          reason: '$f مذكور في الفهرس وغير موجود');
    }
  });
}
