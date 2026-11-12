import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/clock_skew_provider.dart';
import 'package:picpos_erp/services/clock/client_instant.dart';
import 'package:picpos_erp/services/clock/clock_skew.dart';

void main() {
  // ساعة السيرفر الوهمية: 2026-11-12 03:44:39 UTC-08 (= 11:44:39Z).
  var serverNow = DateTime.utc(2026, 11, 12, 11, 44, 39);
  late List<String> logs;
  late ClockSkewMonitor monitor;

  Map<String, String> clientHeaders(DateTime instantUtc, int offsetMin) => {
        'x-client-time': isoWithOffset(
            instantUtc.add(Duration(minutes: offsetMin)))
            .replaceFirst(RegExp(r'[+-]\d{2}:\d{2}$'), formatUtcOffset(offsetMin)),
        'x-client-utc-offset': '$offsetMin',
      };

  setUp(() {
    serverNow = DateTime.utc(2026, 11, 12, 11, 44, 39);
    logs = [];
    monitor = ClockSkewMonitor(
      now: () => serverNow,
      localOffsetMinutes: () => -480,
      sink: logs.add,
    );
  });

  group('headers', () {
    test('isoWithOffset/formatUtcOffset', () {
      expect(formatUtcOffset(180), '+03:00');
      expect(formatUtcOffset(-480), '-08:00');
      expect(formatUtcOffset(330), '+05:30');
      expect(isoWithOffset(DateTime.utc(2026, 1, 2, 3, 4, 5)),
          '2026-01-02T03:04:05.000+00:00');
    });

    test('clockHeaders تحمل الوقت والإزاحة وتُقرأ بلا حساسية للحالة', () {
      final h = clockHeaders(now: DateTime.utc(2026, 1, 2, 3, 4, 5));
      final lower = {for (final e in h.entries) e.key.toLowerCase(): e.value};
      final s = parseClockSample(lower)!;
      expect(s.instant, DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(s.offsetMinutes, 0);
    });

    test('ترويسات ناقصة/فاسدة تُهمَل', () {
      expect(parseClockSample({}), isNull);
      expect(parseClockSample({'x-client-time': 'garbage'}), isNull);
      expect(monitor.observeHeaders('d1', {}), isNull);
    });
  });

  group('server-side detection', () {
    test('نفس اللحظة ونفس المنطقة: لا تحذير ولا سجل', () {
      final r = monitor.observeHeaders(
          'd1', clientHeaders(serverNow, -480))!;
      expect(r.skewMs, 0);
      expect(r.isWarning, isFalse);
      expect(monitor.warning, isNull);
      expect(logs, isEmpty);
    });

    test('منطقة مختلفة بـ11 ساعة (عمّان +03 مقابل -08)', () {
      final r = monitor.observeHeaders('pos-1', clientHeaders(serverNow, 180))!;
      expect(r.skewMs, 0, reason: 'اللحظة المطلقة نفسها');
      expect(r.offsetsDiffer, isTrue);
      expect(r.isWarning, isTrue);
      expect(r.hoursApart, 11);
      expect(monitor.warning?.deviceId, 'pos-1');
      expect(logs.single,
          'device=pos-1 skew=0.0s serverOffset=-08:00 clientOffset=+03:00');
    });

    test('فرق ساعة > دقيقتين بنفس المنطقة يحذّر؛ ≤ دقيقتين لا', () {
      var r = monitor.observeHeaders('d', clientHeaders(
          serverNow.add(const Duration(seconds: 119)), -480))!;
      expect(r.isWarning, isFalse);
      r = monitor.observeHeaders('d', clientHeaders(
          serverNow.add(const Duration(minutes: 5)), -480))!;
      expect(r.isWarning, isTrue);
      expect(r.skewMs, 300000);
      expect(r.hoursApart, 0);
      expect(r.minutesApart, 5);
    });

    test('السجل مرّة كل ساعة لكل جهاز', () {
      final h = clientHeaders(serverNow, 180);
      monitor.observeHeaders('a', h);
      monitor.observeHeaders('a', h);
      serverNow = serverNow.add(const Duration(minutes: 59));
      monitor.observeHeaders('a', clientHeaders(serverNow, 180));
      expect(logs, hasLength(1));
      monitor.observeHeaders('b', clientHeaders(serverNow, 180));
      expect(logs, hasLength(2));
      serverNow = serverNow.add(const Duration(minutes: 2));
      monitor.observeHeaders('a', clientHeaders(serverNow, 180));
      expect(logs, hasLength(3));
    });

    test('إصلاح الجهاز يزيل التحذير؛ والتقادم > 6 ساعات يُسقطه', () {
      monitor.observeHeaders('a', clientHeaders(serverNow, 180));
      expect(monitor.warning, isNotNull);
      monitor.observeHeaders('a', clientHeaders(serverNow, -480));
      expect(monitor.warning, isNull);
      monitor.observeHeaders('a', clientHeaders(serverNow, 180));
      serverNow = serverNow.add(const Duration(hours: 7));
      expect(monitor.warning, isNull);
    });

    test('أسوأ جهاز يُختار', () {
      monitor.observeHeaders('small', clientHeaders(
          serverNow.add(const Duration(minutes: 10)), -480));
      monitor.observeHeaders('big', clientHeaders(serverNow, 180));
      expect(monitor.warning?.deviceId, 'big');
    });

    test('toJson يكشف clockSkewMs/utcOffsetMinutes', () {
      final j = monitor.observeHeaders('a', clientHeaders(serverNow, 180))!.toJson();
      expect(j['clockSkewMs'], 0);
      expect(j['utcOffsetMinutes'], 180);
      expect(j['serverUtcOffsetMinutes'], -480);
    });
  });

  group('client-side detection', () {
    // العميل في عمّان (+03:00) وساعته = serverNow.
    final client = ClockSkewMonitor(
      now: () => serverNow,
      localOffsetMinutes: () => 180,
      sink: (_) {},
    );

    test('ردّ health بإزاحة السيرفر -08:00 يحذّر', () {
      final r = client.observeHealthJson({
        'serverTimeIso': isoWithOffset(serverNow.subtract(const Duration(hours: 8)))
            .replaceFirst('+00:00', '-08:00'),
        'serverUtcOffsetMinutes': -480,
      })!;
      expect(r.deviceId, ClockSkewMonitor.serverKey);
      expect(r.offsetsDiffer, isTrue);
      expect(r.hoursApart, 11);
      expect(client.warning, isNotNull);
    });

    test('serverTime القديم بلا إزاحة يُتجاهل', () {
      expect(client.observeHealthJson({
        'serverTime': '2026-11-12T03:44:39.000',
        'serverUtcOffsetMinutes': -480,
      }), isNull);
    });
  });

  group('banner provider', () {
    test('يتبع المراقب ويختفي بعد الإصلاح', () {
      final c = ProviderContainer(
          overrides: [clockSkewMonitorProvider.overrideWithValue(monitor)]);
      addTearDown(c.dispose);
      c.listen(clockSkewWarningProvider, (_, _) {});
      expect(c.read(clockSkewWarningProvider), isNull);
      monitor.observeHeaders('a', clientHeaders(serverNow, 180));
      expect(c.read(clockSkewWarningProvider)?.hoursApart, 11);
      monitor.observeHeaders('a', clientHeaders(serverNow, -480));
      expect(c.read(clockSkewWarningProvider), isNull);
    });
  });

  group('resolveClientInstant', () {
    final now = DateTime.utc(2026, 11, 12, 11, 44, 39);
    final amman = ClockSample(DateTime.utc(2026), 180);

    test('نص بلا إزاحة يُفسَّر بإزاحة العميل لا بمنطقة السيرفر', () {
      final r = resolveClientInstant('2026-11-12T14:44:39.000',
          serverNow: now, clientClock: amman);
      expect(r.usedClient, isTrue);
      expect(r.instant.toUtc(), DateTime.utc(2026, 11, 12, 11, 44, 39));
    });

    test('نص بإزاحة صريحة أو Z يُحترم', () {
      expect(
          resolveClientInstant('2026-11-12T14:44:39+03:00', serverNow: now)
              .instant
              .toUtc(),
          DateTime.utc(2026, 11, 12, 11, 44, 39));
      expect(
          resolveClientInstant('2026-11-12T11:44:00Z', serverNow: now)
              .instant
              .toUtc(),
          DateTime.utc(2026, 11, 12, 11, 44));
    });

    test('غياب/فساد القيمة ⇒ ساعة السيرفر', () {
      for (final v in [null, '', 'xx', 12]) {
        final r = resolveClientInstant(v, serverNow: now);
        expect(r.source, ClientInstantSource.serverFallback);
        expect(r.instant, now);
      }
    });

    test('أكثر من 10 دقائق في المستقبل ⇒ تثبيت؛ 9 دقائق مقبولة', () {
      var r = resolveClientInstant('2026-11-12T11:54:40Z', serverNow: now);
      expect(r.source, ClientInstantSource.clampedFuture);
      expect(r.instant, now);
      r = resolveClientInstant('2026-11-12T11:53:39Z', serverNow: now);
      expect(r.usedClient, isTrue);
    });

    test('أقدم من 7 أيام ⇒ تثبيت إلا للمصطَفّ أوفلاين', () {
      const old = '2026-11-01T08:00:00Z';
      var r = resolveClientInstant(old, serverNow: now);
      expect(r.source, ClientInstantSource.clampedPast);
      r = resolveClientInstant(old, serverNow: now, offlineQueued: true);
      expect(r.usedClient, isTrue);
      expect(r.instant.toUtc(), DateTime.utc(2026, 11, 1, 8));
      // ضمن 7 أيام مقبول دون علم أوفلاين
      expect(resolveClientInstant('2026-11-06T08:00:00Z', serverNow: now).usedClient,
          isTrue);
    });
  });
}