import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

const _modelPath = 'lib/domain/models/screen_tabs.dart';
final _restoreParentPattern = RegExp(
  r'if \(parentPosition < 0\) \{\s*next\.insert\(childPosition\.clamp\(0, next\.length\)\.toInt\(\), parentIndex\);\s*\}',
);

String FileHash256(String source) =>
    sha256.convert(utf8.encode(source)).toString();

bool _detectParentRestore(String source) =>
    _restoreParentPattern.hasMatch(source);

void main() {
  test('طفرة واحدة تكشف فقدان إعادة فتح الأب بعد إغلاقه', () {
    final original = File(
      _modelPath,
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final match = _restoreParentPattern.firstMatch(original);
    expect(match, isNotNull, reason: 'حارسُ إعادة الأب غير موجود');
    expect(
      FileHash256(match!.group(0)!),
      'c345d3f2994d78323adf0ac2f357d38d30619585c9e78c941b65bebf46849ef8',
      reason: 'نصُّ حارس إعادة الأب تغيّر',
    );
    expect(_detectParentRestore(original), isTrue);

    final mutated = original.replaceFirst(_restoreParentPattern, '');
    expect(FileHash256(mutated), isNot(FileHash256(original)));
    expect(
      _detectParentRestore(mutated),
      isFalse,
      reason: 'الكاشف لم يلاحظ طفرة إسقاط الأب',
    );
    expect(
      FileHash256(File(_modelPath).readAsStringSync().replaceAll('\r\n', '\n')),
      FileHash256(original),
      reason: 'كتبت الطفرة على الملف بدلاً من الذاكرة',
    );
  });
}
