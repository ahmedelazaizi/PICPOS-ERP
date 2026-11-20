// أساسيات مولّد القاعدة الاصطناعية: RNG حتمي، ملفات الحجم (profiles)، التقويم الموسمي.
// لا يستورد شيئاً من lib/ — مكتبة صرفة قابلة للاختبار بمعزل.
// ignore_for_file: avoid_print
import 'dart:math' as math;

/// مولّد عشوائي حتمي (mulberry32). نفس seed ⇒ نفس التسلسل على أي منصة.
class Rng {
  Rng(int seed) : _s = seed & 0xFFFFFFFF;
  int _s;

  /// مولّد فرعي مستقل لكل وحدة (حتى لا يتأثر تسلسل وحدة بتغيّر وحدة أخرى).
  Rng fork(String label) {
    var h = 2166136261;
    for (final c in label.codeUnits) {
      h = ((h ^ c) * 16777619) & 0xFFFFFFFF;
    }
    return Rng((_s ^ h) & 0xFFFFFFFF);
  }

  int nextU32() {
    _s = (_s + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _s;
    t = ((t ^ (t >> 15)) * (t | 1)) & 0xFFFFFFFF;
    t = (t ^ ((t + (((t ^ (t >> 7)) * (t | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    return (t ^ (t >> 14)) & 0xFFFFFFFF;
  }

  double nextDouble() => nextU32() / 4294967296.0;

  /// عدد صحيح في [0, n).
  int nextInt(int n) => n <= 1 ? 0 : nextU32() % n;

  /// عدد صحيح في [lo, hi] شاملاً.
  int range(int lo, int hi) => lo + nextInt(hi - lo + 1);

  bool chance(double p) => nextDouble() < p;

  T pick<T>(List<T> xs) => xs[nextInt(xs.length)];

  /// اختيار موزون: weights بنفس طول xs.
  T weighted<T>(List<T> xs, List<double> weights) {
    final total = weights.fold<double>(0, (a, b) => a + b);
    var r = nextDouble() * total;
    for (var i = 0; i < xs.length; i++) {
      r -= weights[i];
      if (r < 0) return xs[i];
    }
    return xs.last;
  }

  /// توزيع شبه لوغاريتمي (طويل الذيل) في [1, max] — للكميات وشعبية الأصناف.
  int skewed(int max) {
    final u = nextDouble();
    return math.max(1, (math.pow(u, 2.4) * max).ceil());
  }

  /// يقرّب إلى مضاعف [step] (مثلاً 0.05).
  static double roundTo(double v, double step) => (v / step).round() * step;
}

/// أحجام التوليد. large = الحجم المستهدف الكامل؛ small ≈ 1/50؛ medium ≈ 1/8.
class Profile {
  const Profile({
    required this.name,
    required this.months,
    required this.products,
    required this.categories,
    required this.customers,
    required this.suppliers,
    required this.salesInvoices,
    required this.purchaseInvoices,
    required this.employees,
    required this.assets,
    required this.stockAdjustments,
    required this.transfers,
    required this.productionOrders,
    required this.vouchers,
  });

  final String name;
  final int months;
  final int products;
  final int categories;
  final int customers;
  final int suppliers;
  final int salesInvoices;
  final int purchaseInvoices;
  final int employees;
  final int assets;
  final int stockAdjustments;
  final int transfers;
  final int productionOrders;
  final int vouchers;

  static const large = Profile(
    name: 'large',
    months: 24,
    products: 6000,
    categories: 48,
    customers: 1500,
    suppliers: 150,
    salesInvoices: 40000,
    purchaseInvoices: 3000,
    employees: 40,
    assets: 40,
    stockAdjustments: 60,
    transfers: 120,
    productionOrders: 150,
    vouchers: 6000,
  );

  static const medium = Profile(
    name: 'medium',
    months: 12,
    products: 800,
    categories: 24,
    customers: 200,
    suppliers: 30,
    salesInvoices: 5000,
    purchaseInvoices: 400,
    employees: 14,
    assets: 12,
    stockAdjustments: 16,
    transfers: 30,
    productionOrders: 30,
    vouchers: 800,
  );

  static const small = Profile(
    name: 'small',
    months: 2,
    products: 120,
    categories: 12,
    customers: 30,
    suppliers: 6,
    salesInvoices: 800,
    purchaseInvoices: 60,
    employees: 5,
    assets: 4,
    stockAdjustments: 4,
    transfers: 6,
    productionOrders: 6,
    vouchers: 120,
  );

  static Profile byName(String n) {
    switch (n) {
      case 'large':
        return large;
      case 'medium':
        return medium;
      case 'small':
        return small;
    }
    throw ArgumentError('Profile must be small|medium|large (got "$n")');
  }
}

/// تقويم المحاكاة: آخر يوم مُولَّد = أمس؛ بداية = أول الشهر قبل [months] شهراً.
class SimCalendar {
  SimCalendar(DateTime today, int months)
      : end = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 1)),
        start = DateTime(today.year, today.month - months, 1);

  final DateTime start;
  final DateTime end;

  int get dayCount => end.difference(start).inDays + 1;

  DateTime day(int i) => DateTime(start.year, start.month, start.day + i);

  /// وزن موسمي ليوم: إيقاع أسبوعي (الجمعة/السبت أعلى، الأحد أدنى) + ارتفاع نهاية الشهر
  /// + مواسم (رمضان تقريبي/أعياد/نهاية العام) + نمو خطي بطيء. يستعمل التقويم الميلادي فقط.
  double weight(DateTime d, {int? dayIndex}) {
    // الإيقاع الأسبوعي: Mon=1 .. Sun=7
    const weekly = {1: 0.9, 2: 0.88, 3: 0.95, 4: 1.05, 5: 1.35, 6: 1.25, 7: 0.72};
    var w = weekly[d.weekday]!;
    // نهاية الشهر (صرف الرواتب): آخر 4 أيام + أول يومين.
    final lastDay = DateTime(d.year, d.month + 1, 0).day;
    if (d.day >= lastDay - 3) w *= 1.30;
    if (d.day <= 2) w *= 1.12;
    // مواسم: ديسمبر (رأس السنة) ×1.2، يونيو ×0.9 (صيف)، رمضان تقريبي (فبراير-مارس) ×1.15.
    if (d.month == 12) w *= 1.2;
    if (d.month == 2 || d.month == 3) w *= 1.1;
    if (d.month == 6 || d.month == 7) w *= 0.9;
    // نمو بطيء عبر المدة.
    final i = dayIndex ?? d.difference(start).inDays;
    w *= 0.85 + 0.30 * (i / math.max(1, dayCount - 1));
    return w;
  }
}

/// يوزّع [total] على الأيام بنسب [weights] بحيث يكون المجموع بالضبط [total] (حتمي).
List<int> allocate(int total, List<double> weights) {
  final sum = weights.fold<double>(0, (a, b) => a + b);
  final out = <int>[];
  var carry = 0.0;
  var given = 0;
  for (final w in weights) {
    final exact = total * w / sum + carry;
    final n = exact.floor();
    carry = exact - n;
    out.add(n);
    given += n;
  }
  // ما تبقّى من التقريب يُوزَّع على أكبر الأيام وزناً.
  var rest = total - given;
  final idx = List<int>.generate(weights.length, (i) => i)..sort((a, b) => weights[b].compareTo(weights[a]));
  var k = 0;
  while (rest > 0 && idx.isNotEmpty) {
    out[idx[k % idx.length]]++;
    rest--;
    k++;
  }
  return out;
}

/// تنسيق مبلغ بثلاث خانات عشرية (كما تفعل الأداة القياسية) — تجنّب ضجيج الفاصلة العائمة.
double r3(double v) => (v * 1000).round() / 1000;
double r2(double v) => (v * 100).round() / 100;

