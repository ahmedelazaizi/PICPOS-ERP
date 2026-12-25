import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/utils/time_display.dart';
import 'package:picpos_erp/core/utils/windows_time_pattern_io.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/presentation/hr_picpos/hr_attendance_labels.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/treasury_movements_list_picpos.dart'
    show formatMovementTime;

final _midnight = DateTime(2026, 12, 24, 0, 5, 9);
final _morning = DateTime(2026, 12, 24, 9, 5);
final _noon = DateTime(2026, 12, 24, 12, 0);
final _evening = DateTime(2026, 12, 24, 15, 5);

void main() {
  tearDown(() => debugShortTimePattern = null);

  List<String> all({required bool arabic}) => [
        for (final t in [_midnight, _morning, _noon, _evening])
          formatClock(t, arabic: arabic),
      ];

  test('١٢ ساعة: صباحاً ومساءً بالعربية والإنجليزية', () {
    debugShortTimePattern = 'h:mm tt';
    expect(all(arabic: true), ['12:05 ص', '9:05 ص', '12:00 م', '3:05 م']);
    expect(all(arabic: false), ['12:05 AM', '9:05 AM', '12:00 PM', '3:05 PM']);
    debugShortTimePattern = 'hh:mm tt';
    expect(formatClock(_evening, arabic: false), '03:05 PM');
  });

  test('٢٤ ساعة: بلا لاحقة، والصفرُ البادئ كما في ويندوز', () {
    debugShortTimePattern = 'HH:mm';
    expect(all(arabic: true), ['00:05', '09:05', '12:00', '15:05']);
    expect(all(arabic: false), ['00:05', '09:05', '12:00', '15:05']);
    debugShortTimePattern = "H 'h' mm";
    expect(formatClock(_morning), '9:05', reason: 'المقتبسُ ليس رمزَ ١٢ ساعة');
  });

  test('الثواني، ولغةُ الواجهة هي الافتراض', () {
    debugShortTimePattern = 'h:mm tt';
    addTearDown(() => I18nCatalog.setLocale(const Locale('ar', 'EG')));
    expect(formatClock(_midnight, seconds: true), '12:05:09 ص');
    I18nCatalog.setLocale(const Locale('en'));
    expect(formatClock(_midnight, seconds: true), '12:05:09 AM');
    expect(formatDateClock(_evening), '2026-12-24 3:05 PM');
  });

  test('وقتُ القالب المطبوع ووقتُ الحضور يتبعان الإعداد', () {
    debugShortTimePattern = 'h:mm tt';
    final payload = PrintPayload(
      invoiceNumber: '1',
      date: _evening,
      companyName: 'x',
      companyAddress: '',
      companyPhone: '',
      subtotal: 0,
      discount: 0,
      tax: 0,
      deliveryFee: 0,
      total: 0,
      paid: 0,
      remaining: 0,
    );
    expect(resolveKnownContentValue('time', payload), '3:05 م');
    expect(hrTime(_evening), '3:05 م');
    expect(formatMovementTime(_evening, _noon), 'اليوم 3:05 م');
  });

  test('القارئُ الأصليّ يعيد sShortTime المسجَّل في ويندوز', () async {
    final reg = await Process.run('reg', [
      'query',
      r'HKCU\Control Panel\International',
      '/v',
      'sShortTime',
    ]);
    final registered = RegExp(r'sShortTime\s+REG_SZ\s+(.*?)\s*$',
            multiLine: true)
        .firstMatch('${reg.stdout}')!
        .group(1);
    expect(readWindowsShortTimePattern(), registered);
  }, skip: Platform.isWindows ? false : 'Windows only');
}
