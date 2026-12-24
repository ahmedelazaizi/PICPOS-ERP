import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/presentation/finance_performance_picpos/finance_format.dart';

void main() {
  test('«الأداء المالي» بخانات العملة: ٣ للدينار و٢ للجنيه', () {
    addTearDown(() => AppConstants.setCurrency('JOD'));
    AppConstants.setCurrency('JOD');
    expect(fmtMoney(22800), '22,800.000 JOD');
    expect(fmtAmount(0), '0.000');
    AppConstants.setCurrency('EGP');
    expect(fmtMoney(22800), '22,800.00 EGP');
    expect(fmtAmount(0), '0.00');
  });
}
