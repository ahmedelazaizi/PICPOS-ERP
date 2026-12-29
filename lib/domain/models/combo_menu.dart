// ما يُعرض للكاشير حين يلمس صنفَ كومبو: مجموعاتُه وبدائلُها كما عُرّفت.

class ComboChoice {
  const ComboChoice({
    required this.gid,
    required this.name,
    this.quantity = 1,
    this.extraPrice = 0,
    this.isDefault = false,
  });

  /// المعرّفُ العامُّ للبند: به يُحفظ الاختيار.
  final String gid;
  final String name;

  /// كميّةُ المكوّن في الوجبة الواحدة.
  final double quantity;
  final double extraPrice;
  final bool isDefault;
}

class ComboMenuGroup {
  const ComboMenuGroup({
    required this.name,
    required this.choices,
    this.minSelect = 1,
    this.maxSelect = 1,
  });

  final String name;
  final int minSelect;
  final int maxSelect;
  final List<ComboChoice> choices;

  /// مكوّنٌ ثابت: لا يُسأل عنه الكاشير.
  bool get isFixed =>
      choices.length == 1 && minSelect == maxSelect && minSelect > 0;

  bool accepts(int count) => count >= minSelect && count <= maxSelect;
}

class ComboMenu {
  const ComboMenu(this.groups);

  final List<ComboMenuGroup> groups;

  bool get isFixed => groups.every((g) => g.isFixed);

  /// ما يُختار قبل أن يلمس الكاشيرُ شيئاً: الثابتُ، ثم المعلَّمُ افتراضياً.
  List<List<String>> get initial => [
        for (final g in groups)
          g.isFixed
              ? List.filled(g.minSelect, g.choices.single.gid)
              : [
                  for (final c in g.choices)
                    if (c.isDefault) c.gid,
                ].take(g.maxSelect).toList(),
      ];

  bool accepts(List<List<String>> chosen) => [
        for (final (index, g) in groups.indexed)
          g.accepts(chosen[index].length),
      ].every((ok) => ok);

  double extraOf(Iterable<String> chosen) {
    final prices = {
      for (final g in groups)
        for (final c in g.choices) c.gid: c.extraPrice,
    };
    return chosen.fold<double>(0, (sum, gid) => sum + (prices[gid] ?? 0));
  }
}
