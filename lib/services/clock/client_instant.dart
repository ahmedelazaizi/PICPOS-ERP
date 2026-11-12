// تحديد لحظة المستند من توقيت العميل (لحظة البيع الفعلية) بدل ساعة السيرفر.
//
// قاعدة التخزين: Drift يحفظ DateTime كثواني Unix (لحظة مطلقة) ويقرؤها محلية؛
// لذا يكفي أن نحوّل ما أرسله العميل إلى **لحظة صحيحة** — لا نخلط UTC بمحلي.
// نصٌّ بلا إزاحة (مثل `2026-11-12T14:44:39`) كان يُفسَّر بمنطقة السيرفر
// فيزيح اللحظة بفارق المنطقتين؛ هنا يُفسَّر بإزاحة العميل (`X-Client-Utc-Offset`).
import 'clock_skew.dart' show ClockSample;

/// أقصى تقدّم عن ساعة السيرفر يُقبل قبل التثبيت على ساعة السيرفر.
const Duration kClientInstantMaxFuture = Duration(minutes: 10);

/// أقصى تأخّر يُقبل لمستند حيّ (غير مُصطَفّ أوفلاين).
const Duration kClientInstantMaxPast = Duration(days: 7);

enum ClientInstantSource { client, serverFallback, clampedFuture, clampedPast }

class ClientInstantResult {
  /// لحظة المستند (محلية) — ساعة السيرفر عند الغياب/التثبيت.
  final DateTime instant;
  final ClientInstantSource source;
  const ClientInstantResult(this.instant, this.source);

  bool get usedClient => source == ClientInstantSource.client;
  bool get clamped =>
      source == ClientInstantSource.clampedFuture ||
      source == ClientInstantSource.clampedPast;
}

final RegExp _zone = RegExp(r'(Z|[+-]\d{2}(:?\d{2})?)$', caseSensitive: false);
final RegExp _naive = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,6}))?)?)?$');

/// يحوّل [raw] إلى لحظة؛ `null` إن لم يُفهم.
DateTime? parseClientInstant(String raw, {int? clientOffsetMinutes}) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  // بتاريخ-ووقت يحمل إزاحة صريحة: Dart يحترمها.
  final timePart = s.contains('T') || s.contains(' ') ? s : null;
  if (timePart != null && _zone.hasMatch(s)) {
    return DateTime.tryParse(s)?.toLocal();
  }
  final m = _naive.firstMatch(s);
  if (m == null) return DateTime.tryParse(s)?.toLocal();
  if (clientOffsetMinutes == null) return DateTime.tryParse(s); // السلوك القديم
  final frac = (m.group(7) ?? '').padRight(6, '0');
  final wall = DateTime.utc(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
    int.tryParse(m.group(4) ?? '') ?? 0,
    int.tryParse(m.group(5) ?? '') ?? 0,
    int.tryParse(m.group(6) ?? '') ?? 0,
    int.parse(frac.substring(0, 3)),
    int.parse(frac.substring(3, 6)),
  );
  return wall.subtract(Duration(minutes: clientOffsetMinutes)).toLocal();
}

/// يختار لحظة المستند: توقيت العميل إن وُجد وكان معقولاً، وإلا ساعة السيرفر.
///
/// - بعد أكثر من [maxFuture] عن [serverNow] ⇒ تُثبَّت على [serverNow].
/// - قبل أكثر من [maxPast] ⇒ تُثبَّت على [serverNow] **ما لم** يكن
///   [offlineQueued] (بيع مُصطَفّ أوفلاين يحمل وقته الأصلي).
ClientInstantResult resolveClientInstant(
  Object? raw, {
  required DateTime serverNow,
  ClockSample? clientClock,
  bool offlineQueued = false,
  Duration maxFuture = kClientInstantMaxFuture,
  Duration maxPast = kClientInstantMaxPast,
}) {
  final parsed = raw is String
      ? parseClientInstant(raw, clientOffsetMinutes: clientClock?.offsetMinutes)
      : null;
  if (parsed == null) {
    return ClientInstantResult(serverNow, ClientInstantSource.serverFallback);
  }
  if (parsed.isAfter(serverNow.add(maxFuture))) {
    return ClientInstantResult(serverNow, ClientInstantSource.clampedFuture);
  }
  if (!offlineQueued && parsed.isBefore(serverNow.subtract(maxPast))) {
    return ClientInstantResult(serverNow, ClientInstantSource.clampedPast);
  }
  return ClientInstantResult(parsed, ClientInstantSource.client);
}