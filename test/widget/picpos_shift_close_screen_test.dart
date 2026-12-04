import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/screens/shift_close_picpos_screen.dart';

void main() {
  // ع-3/B2: كان الاختبار يبني `ShiftCloseScreen` القديمة (حُذفت مع ملفها
  // الميت)؛ صار يبني الشاشة الحيّة `ShiftClosePicposScreen` التي يبنيها
  // الكتالوج (`app_main_screen_catalog.dart`).
  testWidgets('ShiftClosePicposScreen موجودة وقابلة للإنشاء', (t) async {
    expect(const ShiftClosePicposScreen(), isA<Widget>());
  });
}
