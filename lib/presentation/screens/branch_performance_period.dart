// حدودُ فترات شاشة أداء الفروع — الطرفان شاملان، والأسبوعُ يبدأ السبت.

typedef BranchPeriodRange = ({DateTime from, DateTime to});

/// آخرُ ثانيةٍ في يوم [d] (التواريخ مخزّنة بالثواني).
DateTime _endOfDay(DateTime d) =>
    DateTime(d.year, d.month, d.day + 1).subtract(const Duration(seconds: 1));

/// [period]: `today` · `week` · `month` · `year`.
BranchPeriodRange branchPeriodRange(String period, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final from = switch (period) {
    'today' => today,
    // `weekday`: الاثنين 1 … الأحد 7؛ و`(weekday + 1) % 7` = أيامٌ منذ السبت.
    'week' =>
      DateTime(today.year, today.month, today.day - (today.weekday + 1) % 7),
    'year' => DateTime(now.year),
    _ => DateTime(now.year, now.month),
  };
  return (from: from, to: _endOfDay(today));
}

/// الفترة المخصّصة تشمل يومها الأخير كاملاً.
BranchPeriodRange branchCustomRange(DateTime start, DateTime end) =>
    (from: DateTime(start.year, start.month, start.day), to: _endOfDay(end));
