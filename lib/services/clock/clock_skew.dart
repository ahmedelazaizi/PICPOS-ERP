// كشف انحراف ساعة/منطقة زمنية بين السيرفر والأجهزة (CLOCK-SKEW).
//
// العميل يرسل مع كل طلب `X-Client-Time` (ISO مع الإزاحة) و`X-Client-Utc-Offset`
// (دقائق). السيرفر يقارنها بساعته ويحتفظ بآخر قياس لكل جهاز، ويسجّل
// `[CLOCK-SKEW] ...` مرّة كل ساعة لكل جهاز. العميل يقيس العكس من رد
// `/api/health` (serverTime + serverUtcOffsetMinutes). لا شيء هنا يعدّل بيانات.
import 'package:flutter/foundation.dart';

import '../../core/logging/diagnostic_logger.dart';

/// فرق الساعة المسموح قبل التحذير.
const Duration kClockSkewThreshold = Duration(minutes: 2);

/// أقصى تكرار لسطر السجل لكل جهاز.
const Duration kClockSkewLogInterval = Duration(hours: 1);

/// أقدم قياس يُعتدّ به في إظهار الشريط.
const Duration kClockSkewReportTtl = Duration(hours: 6);

const String kClockTimeHeader = 'X-Client-Time';
const String kClockOffsetHeader = 'X-Client-Utc-Offset';

String _two(int n) => n.toString().padLeft(2, '0');

/// `+HH:MM` / `-HH:MM`.
String formatUtcOffset(int minutes) {
  final sign = minutes < 0 ? '-' : '+';
  final a = minutes.abs();
  return '$sign${_two(a ~/ 60)}:${_two(a % 60)}';
}

/// ISO-8601 مع إزاحة المنطقة (مثل `2026-11-12T14:44:39.000+03:00`).
String isoWithOffset(DateTime d) {
  final off = d.isUtc ? Duration.zero : d.timeZoneOffset;
  final y = d.year.toString().padLeft(4, '0');
  final ms = d.millisecond.toString().padLeft(3, '0');
  return '$y-${_two(d.month)}-${_two(d.day)}T${_two(d.hour)}:${_two(d.minute)}:'
      '${_two(d.second)}.$ms${formatUtcOffset(off.inMinutes)}';
}

/// ترويسات الساعة التي يرسلها العميل (الوقت قابل للحقن في الاختبار).
Map<String, String> clockHeaders({DateTime? now}) {
  final t = now ?? DateTime.now();
  final off = t.isUtc ? 0 : t.timeZoneOffset.inMinutes;
  return {kClockTimeHeader: isoWithOffset(t), kClockOffsetHeader: '$off'};
}

/// لحظة + إزاحة منطقة كما أرسلها جهاز.
class ClockSample {
  final DateTime instant;
  final int offsetMinutes;
  const ClockSample(this.instant, this.offsetMinutes);
}

final RegExp _offsetTail = RegExp(r'([+-])(\d{2}):?(\d{2})$');

/// يقرأ الترويستين (غير حسّاس لحالة الأحرف)؛ `null` إن غابتا/فسدتا.
ClockSample? parseClockSample(Map<String, String> headers) {
  String? get(String name) {
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == name.toLowerCase()) return e.value;
    }
    return null;
  }

  final raw = get(kClockTimeHeader)?.trim();
  if (raw == null || raw.isEmpty) return null;
  final instant = DateTime.tryParse(raw);
  if (instant == null) return null;
  var off = int.tryParse(get(kClockOffsetHeader)?.trim() ?? '');
  if (off == null) {
    final m = _offsetTail.firstMatch(raw);
    if (m != null) {
      off = (int.parse(m.group(2)!) * 60 + int.parse(m.group(3)!)) *
          (m.group(1) == '-' ? -1 : 1);
    } else if (raw.endsWith('Z')) {
      off = 0;
    }
  }
  if (off == null || off.abs() > 14 * 60 + 59) return null;
  return ClockSample(instant, off);
}

/// قياس واحد: `skewMs = ساعة الجهاز − ساعة السيرفر` (موجب = الجهاز متقدّم).
class ClockSkewReport {
  final String deviceId;
  final int skewMs;
  final int serverOffsetMinutes;
  final int clientOffsetMinutes;
  final DateTime observedAt;

  const ClockSkewReport({
    required this.deviceId,
    required this.skewMs,
    required this.serverOffsetMinutes,
    required this.clientOffsetMinutes,
    required this.observedAt,
  });

  bool get offsetsDiffer => serverOffsetMinutes != clientOffsetMinutes;

  bool get isWarning =>
      skewMs.abs() > kClockSkewThreshold.inMilliseconds || offsetsDiffer;

  /// حجم الفرق بالدقائق: فرق المنطقتين إن اختلفتا وإلا فرق الساعة.
  int get minutesApart => offsetsDiffer
      ? (serverOffsetMinutes - clientOffsetMinutes).abs()
      : (skewMs.abs() / 60000).round();

  /// عدد الساعات للعرض (يُقرَّب لأعلى حدّ أدنى 1 حين يوجد فرق ≥ ساعة).
  int get hoursApart => (minutesApart / 60).round();

  String toLogLine() => 'device=$deviceId skew=${(skewMs / 1000).toStringAsFixed(1)}s '
      'serverOffset=${formatUtcOffset(serverOffsetMinutes)} '
      'clientOffset=${formatUtcOffset(clientOffsetMinutes)}';

  Map<String, Object> toJson() => {
        'deviceId': deviceId,
        'clockSkewMs': skewMs,
        'utcOffsetMinutes': clientOffsetMinutes,
        'serverUtcOffsetMinutes': serverOffsetMinutes,
      };
}

typedef ClockLogSink = void Function(String line);

void _defaultSink(String line) => DiagnosticLogger.log('CLOCK-SKEW', line);

/// يجمع قياسات الأجهزة (سيرفر) أو قياس السيرفر (عميل) ويُخبر الواجهة.
class ClockSkewMonitor extends ChangeNotifier {
  ClockSkewMonitor({
    DateTime Function()? now,
    int Function()? localOffsetMinutes,
    ClockLogSink? sink,
  })  : _now = now ?? DateTime.now,
        _localOffset = localOffsetMinutes,
        _sink = sink ?? _defaultSink;

  static final ClockSkewMonitor instance = ClockSkewMonitor();

  /// معرّف مدخل القياس الذي يخصّ السيرفر على جهة العميل.
  static const String serverKey = 'server';

  final DateTime Function() _now;
  final int Function()? _localOffset;
  final ClockLogSink _sink;
  final Map<String, ClockSkewReport> _reports = {};
  final Map<String, DateTime> _lastLogged = {};

  /// جهة السيرفر: قياس جهاز [deviceId] من ترويسات طلبه.
  ClockSkewReport? observeHeaders(String deviceId, Map<String, String> headers) {
    final s = parseClockSample(headers);
    if (s == null || deviceId.isEmpty) return null;
    final now = _now();
    return _record(ClockSkewReport(
      deviceId: deviceId,
      skewMs: s.instant.difference(now).inMilliseconds,
      serverOffsetMinutes: _localOffset?.call() ?? now.timeZoneOffset.inMinutes,
      clientOffsetMinutes: s.offsetMinutes,
      observedAt: now,
    ));
  }

  /// جهة العميل: قياس السيرفر من ردّ `/api/health`.
  ClockSkewReport? observeServer({
    required DateTime serverInstant,
    required int serverOffsetMinutes,
  }) {
    final now = _now();
    return _record(ClockSkewReport(
      deviceId: serverKey,
      skewMs: now.difference(serverInstant).inMilliseconds,
      serverOffsetMinutes: serverOffsetMinutes,
      clientOffsetMinutes: _localOffset?.call() ?? now.timeZoneOffset.inMinutes,
      observedAt: now,
    ));
  }

  /// يقرأ حقول `/api/health` (`serverTime` ISO مع إزاحة، `serverUtcOffsetMinutes`).
  ClockSkewReport? observeHealthJson(Map<String, dynamic> json) {
    final t = json['serverTimeIso'] ?? json['serverTime'];
    final off = json['serverUtcOffsetMinutes'];
    final instant = t is String ? DateTime.tryParse(t) : null;
    if (instant == null || off is! num || t is! String) return null;
    // serverTime القديم بلا إزاحة يُفسَّر بتوقيت الجهاز فيُخفي الفرق؛ نتجاهله.
    if (!_offsetTail.hasMatch(t) && !t.endsWith('Z')) return null;
    return observeServer(serverInstant: instant, serverOffsetMinutes: off.toInt());
  }

  ClockSkewReport _record(ClockSkewReport r) {
    final before = warning;
    _reports[r.deviceId] = r;
    if (r.isWarning) {
      final last = _lastLogged[r.deviceId];
      if (last == null || r.observedAt.difference(last) >= kClockSkewLogInterval) {
        _lastLogged[r.deviceId] = r.observedAt;
        _sink(r.toLogLine());
      }
    }
    final after = warning;
    if (before?.deviceId != after?.deviceId ||
        before?.skewMs != after?.skewMs ||
        before?.serverOffsetMinutes != after?.serverOffsetMinutes ||
        before?.clientOffsetMinutes != after?.clientOffsetMinutes) {
      notifyListeners();
    }
    return r;
  }

  /// آخر قياس لجهاز (أو `null`).
  ClockSkewReport? reportFor(String deviceId) => _reports[deviceId];

  /// أسوأ تحذير حيّ (لم يُهمل بالتقادم) أو `null`.
  ClockSkewReport? get warning {
    final now = _now();
    ClockSkewReport? worst;
    for (final r in _reports.values) {
      if (!r.isWarning || now.difference(r.observedAt) > kClockSkewReportTtl) {
        continue;
      }
      if (worst == null || r.minutesApart > worst.minutesApart) worst = r;
    }
    return worst;
  }

  void reset() {
    _reports.clear();
    _lastLogged.clear();
    notifyListeners();
  }
}