// قواعد نقاط الولاء الخالصة (بلا قاعدة بيانات) — قرارُ المحاسب المعتمد:
//   1-أ أساسُ الكسب  : الصافي بعد الخصم وقبل الضريبة، بلا التوصيل وبلا الجزء
//                      المسدَّد بالنقاط، تقريبٌ لأسفل (floor).
//   1-ب البيعُ الآجل : تُكسب النقاطُ عند البيع وتبقى «معلّقة» حتى السداد.
//   1-هـ الانتهاء    : مدّةٌ ثابتةٌ من تاريخ الكسب، الأقدمُ يُستهلك أوّلاً (FIFO)
//                      محسوباً من دفتر الحركات (بلا جدول دُفعات).
//   1-و المرتجع      : عجزُ الرصيد يُخصم **قيمتُه** من الرد بدل القصّ الصامت.
//
// أنواعُ حركات الدفتر (`loyalty_transactions.type`) — بلا تغيير بنية:
//   earn            +N  متاحة فوراً (بيعٌ مسدَّد)
//   earn_pending    +N  معلّقة (بيعٌ آجل): لا تدخل الرصيدَ المتاح
//   pending_release +N  تحرّرُ معلّقةٍ عند السداد الكامل (تدخل الرصيد المتاح)
//   pending_cancel  −N  إلغاءُ معلّقةٍ (إلغاء/مرتجع قبل السداد): لا تمسّ الرصيد
//   reverse         −N  عكسُ كسبٍ متاح (مرتجع/إلغاء)
//   redeem          −N  استبدال؛ reverse_redeem +N إعادةُ نقاطٍ مصروفة
//   expire          −N  انتهاءُ صلاحيةٍ لدفعةٍ (مفتاحٌ فريدٌ لكلّ دفعة)
//   adjust          ±N  تعديلٌ يدويّ
import 'dart:math' as math;

/// مفتاحُ إعداد مدّة الصلاحية بالأشهر (0 = لا تنتهي). الافتراضيّ 12.
const String kLoyaltyExpiryMonthsKey = 'loyalty_expiry_months';
const int kLoyaltyDefaultExpiryMonths = 12;

/// نافذةُ التحذير من قرب الانتهاء بالأيام.
const int kLoyaltyExpiryWarnDays = 30;

/// أنواعُ الحركات التي لا تمسّ الرصيدَ المتاح (`current_balance`).
const Set<String> kLoyaltyNonBalanceTypes = {'earn_pending', 'pending_cancel'};

/// أساسُ كسب فاتورة = الإجمالي − الضريبة − التوصيل (أي الصافي بعد الخصم، بما
/// فيه خصمُ النقاط نفسُه، وقبل الضريبة). لا يقلّ عن صفر.
double loyaltyEarnBase({
  required double total,
  required double tax,
  required double deliveryFee,
}) {
  final v = total - tax - deliveryFee;
  return v <= 0 ? 0 : (v * 1000).round() / 1000;
}

/// نقاطُ الكسب: `floor(أساس × معدّل)` (يُضاف إبسيلون ضدّ خطأ الفاصلة العائمة).
int loyaltyEarnPoints(double base, double rate) {
  if (base <= 0 || rate <= 0) return 0;
  return (base * rate + 1e-9).floor();
}

/// إضافةُ أشهرٍ لتاريخٍ مع قصّ اليوم لآخر الشهر (31 يناير + شهر = 28/29 فبراير).
DateTime loyaltyAddMonths(DateTime d, int months) {
  final total = d.month - 1 + months;
  final y = d.year + (total / 12).floor();
  final m = total % 12 + 1;
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(
      y, m, math.min(d.day, last), d.hour, d.minute, d.second, d.millisecond);
}

/// حركةٌ من الدفتر بالقدر اللازم لحساب الدُفعات.
class LoyaltyLedgerEntry {
  const LoyaltyLedgerEntry({
    required this.id,
    required this.type,
    required this.points,
    required this.at,
    this.saleId,
    this.notes,
  });
  final int id;
  final String type;

  /// بإشارتها الصحيحة (الاستبدالُ سالب).
  final int points;
  final DateTime at;
  final int? saleId;
  final String? notes;
}

/// دفعةُ نقاطٍ (كسبٌ/تحريرٌ/إعادةٌ/تعديلٌ موجب) وما بقي منها.
class LoyaltyLot {
  LoyaltyLot({
    required this.entryId,
    required this.type,
    required this.earnedAt,
    required this.initial,
    required this.saleId,
    required this.notes,
  }) : remaining = initial;
  final int entryId;
  final String type;
  final DateTime earnedAt;
  final int initial;
  final int? saleId;
  final String? notes;
  int remaining;

  DateTime expiresAt(int months) => loyaltyAddMonths(earnedAt, months);
}

/// دفعاتُ عميلٍ في برنامجٍ: تُرتَّب الحركاتُ بالتاريخ ثم المعرّف؛ الموجبُ يفتح
/// دفعة، والسالبُ يستهلك الأقدمَ أوّلاً. وعكسُ كسبِ فاتورةٍ (`reverse`) يستهلك
/// أوّلاً دفعاتِ الفاتورة نفسِها ثم الأقدم. معلَّقُ النقاط وإلغاؤه خارج الحساب.
List<LoyaltyLot> computeLoyaltyLots(Iterable<LoyaltyLedgerEntry> entries) {
  final sorted = entries.toList()
    ..sort((a, b) {
      final c = a.at.compareTo(b.at);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final lots = <LoyaltyLot>[];
  for (final e in sorted) {
    if (kLoyaltyNonBalanceTypes.contains(e.type)) continue;
    if (e.points > 0) {
      lots.add(LoyaltyLot(
        entryId: e.id,
        type: e.type,
        earnedAt: e.at,
        initial: e.points,
        saleId: e.saleId,
        notes: e.notes,
      ));
    } else if (e.points < 0) {
      var need = -e.points;
      if (e.type == 'reverse' && e.saleId != null) {
        for (final l in lots) {
          if (need == 0) break;
          if (l.saleId != e.saleId || l.remaining == 0) continue;
          final take = math.min(need, l.remaining);
          l.remaining -= take;
          need -= take;
        }
      }
      for (final l in lots) {
        if (need == 0) break;
        if (l.remaining == 0) continue;
        final take = math.min(need, l.remaining);
        l.remaining -= take;
        need -= take;
      }
    }
  }
  return lots;
}

/// ما تنتهي صلاحيتُه في الفترة (`now`, `now + days`]. لا انتهاءَ إن كانت المدّة 0.
int loyaltyExpiringWithin(
  List<LoyaltyLot> lots, {
  required DateTime now,
  required int months,
  int days = kLoyaltyExpiryWarnDays,
}) {
  if (months <= 0) return 0;
  final limit = now.add(Duration(days: days));
  var n = 0;
  for (final l in lots) {
    if (l.remaining <= 0) continue;
    final x = l.expiresAt(months);
    if (x.isAfter(now) && !x.isAfter(limit)) n += l.remaining;
  }
  return n;
}

/// أقربُ تاريخ انتهاءٍ لدفعةٍ فيها رصيد (أو null).
DateTime? loyaltyNextExpiry(List<LoyaltyLot> lots, int months) {
  if (months <= 0) return null;
  DateTime? best;
  for (final l in lots) {
    if (l.remaining <= 0) continue;
    final x = l.expiresAt(months);
    if (best == null || x.isBefore(best)) best = x;
  }
  return best;
}

/// نتيجةُ خصمِ عجزِ النقاط من الرد: الذمّةُ لا يُخصم منها قبل النقد/البنك لأنّ
/// الرد الفعليَّ هو ما استحقّه العميل مالاً (المذكّرة 1-و: يُخصم من الرد، وإلا
/// من تخفيض الذمّة).
class LoyaltyRefundAdjustment {
  const LoyaltyRefundAdjustment({
    required this.cash,
    required this.bank,
    required this.ar,
    required this.deducted,
    required this.uncovered,
  });
  final double cash;
  final double bank;
  final double ar;

  /// ما خُصم فعلاً من الرد.
  final double deducted;

  /// ما لم يكفِ الرد لتغطيته (يبقى عجزاً مسجَّلاً في الملاحظة).
  final double uncovered;
}

LoyaltyRefundAdjustment applyLoyaltyShortfallToRefund({
  required double cash,
  required double bank,
  required double ar,
  required double shortfallValue,
}) {
  var left = shortfallValue <= 0 ? 0.0 : shortfallValue;
  double take(double from) {
    final t = math.min(left, from);
    left -= t;
    return from - t;
  }

  final newCash = take(cash);
  final newBank = take(bank);
  final newAr = take(ar);
  final deducted = shortfallValue <= 0 ? 0.0 : shortfallValue - left;
  return LoyaltyRefundAdjustment(
    cash: newCash,
    bank: newBank,
    ar: newAr,
    deducted: (deducted * 1000).round() / 1000,
    uncovered: (left * 1000).round() / 1000,
  );
}

/// الوسمُ في الملاحظة: عجزُ النقاط المخصومُ من الرد `|sf=<points>:<value>|`.
String loyaltyShortfallTag(int points, double value) =>
    '|sf=$points:${value.toStringAsFixed(3)}|';

({int points, double value})? loyaltyShortfallFromNote(String? notes) {
  if (notes == null) return null;
  final m = RegExp(r'\|sf=(\d+):([0-9.]+)\|').firstMatch(notes);
  if (m == null) return null;
  return (points: int.parse(m.group(1)!), value: double.parse(m.group(2)!));
}
