import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ترتيب أعمدة الجدول وما أُخفي منها وما ثُبِّت. لا يتغير بعد إنشائه.
@immutable
class ReportGridLayout {
  const ReportGridLayout({
    required this.order,
    this.hidden = const {},
    this.pinned = const {},
  });

  /// كل الأعمدة المتاحة بترتيبها، و[shown] وحدها ظاهرة.
  factory ReportGridLayout.initial(
    Iterable<String> available,
    Iterable<String> shown,
  ) {
    final visible = shown.toSet();
    return ReportGridLayout(
      order: [...available],
      hidden: {
        for (final id in available)
          if (!visible.contains(id)) id,
      },
    );
  }

  /// `null` لنص تالف أو بصيغة أحدث: يُفتح التقرير بأعمدته الافتراضية.
  static ReportGridLayout? tryDecode(String? source) {
    if (source == null) return null;
    try {
      final json = jsonDecode(source);
      if (json is! Map || json['v'] != _version) return null;
      List<String> ids(String key) => List<String>.from(json[key] as List);
      return ReportGridLayout(
        order: ids('order'),
        hidden: ids('hidden').toSet(),
        pinned: ids('pinned').toSet(),
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  static const int _version = 1;

  final List<String> order;
  final Set<String> hidden;
  final Set<String> pinned;

  String encode() => jsonEncode({
        'v': _version,
        'order': order,
        'hidden': [...hidden],
        'pinned': [...pinned],
      });

  bool isVisible(String id) => !hidden.contains(id);

  /// الأعمدة الظاهرة كما تُرسم: المثبَّتة أولاً ثم الباقي، كلٌّ بترتيبه.
  List<String> get visible => [
        for (final id in order)
          if (isVisible(id) && pinned.contains(id)) id,
        for (final id in order)
          if (isVisible(id) && !pinned.contains(id)) id,
      ];

  /// آخر عمود ظاهر لا يُخفى: جدول بلا أعمدة لا يُستعاد منه.
  ReportGridLayout withVisible(String id, {required bool visible}) {
    if (!visible && isVisible(id) && order.where(isVisible).length == 1) {
      return this;
    }
    return ReportGridLayout(
      order: order,
      pinned: pinned,
      hidden: visible ? ({...hidden}..remove(id)) : {...hidden, id},
    );
  }

  ReportGridLayout withPinned(String id, {required bool pinned}) =>
      ReportGridLayout(
        order: order,
        hidden: hidden,
        pinned: pinned ? {...this.pinned, id} : ({...this.pinned}..remove(id)),
      );

  /// ينقل العمود ليصير في الموضع [index] من [order].
  ReportGridLayout moved(String id, int index) {
    final next = [...order]..remove(id);
    next.insert(index.clamp(0, next.length), id);
    return ReportGridLayout(order: next, hidden: hidden, pinned: pinned);
  }

  /// يوفّق تخطيطاً محفوظاً مع المتاح الآن في [initial]: المحجوب أو المحذوف
  /// يسقط، والجديد يُضاف بحالته الافتراضية.
  ReportGridLayout reconciledWith(ReportGridLayout initial) {
    final available = initial.order.toSet();
    final known = order.toSet();
    final result = ReportGridLayout(
      order: [
        for (final id in order)
          if (available.contains(id)) id,
        for (final id in initial.order)
          if (!known.contains(id)) id,
      ],
      hidden: {
        ...hidden.where(available.contains),
        for (final id in initial.hidden)
          if (!known.contains(id)) id,
      },
      pinned: {...pinned.where(available.contains)},
    );
    return result.visible.isEmpty ? initial : result;
  }

  @override
  bool operator ==(Object other) =>
      other is ReportGridLayout &&
      listEquals(other.order, order) &&
      setEquals(other.hidden, hidden) &&
      setEquals(other.pinned, pinned);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(order),
        Object.hashAllUnordered(hidden),
        Object.hashAllUnordered(pinned),
      );
}

/// حفظ تخطيط الأعمدة لكل مستخدم وتقرير.
abstract interface class ReportGridLayoutStore {
  Future<ReportGridLayout?> load(String reportId);

  /// `null` يمسح المحفوظ ويعيد التقرير إلى أعمدته الافتراضية.
  Future<void> save(String reportId, ReportGridLayout? layout);
}

/// على هذا الجهاز، والمفتاح برقم المستخدم: مستخدمان على جهاز واحد لا يغيّر
/// أحدهما أعمدة الآخر.
class DeviceReportGridLayoutStore implements ReportGridLayoutStore {
  const DeviceReportGridLayoutStore({required this.userId});

  final int userId;

  String _key(String reportId) => 'report_grid_layout.$userId.$reportId';

  @override
  Future<ReportGridLayout?> load(String reportId) async {
    final prefs = await SharedPreferences.getInstance();
    return ReportGridLayout.tryDecode(prefs.getString(_key(reportId)));
  }

  @override
  Future<void> save(String reportId, ReportGridLayout? layout) async {
    final prefs = await SharedPreferences.getInstance();
    if (layout == null) {
      await prefs.remove(_key(reportId));
    } else {
      await prefs.setString(_key(reportId), layout.encode());
    }
  }
}
