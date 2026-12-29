import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../domain/reporting/reporting.dart';
import '../shell/reports_center_controller.dart';

/// مفضلة المستخدم وأخيراته وعروضه المحفوظة، وأثرها على التقرير المفتوح.
///
/// كل فعل يعيد `null` عند نجاحه، أو رسالة فشله للعرض.
class ReportLibraryController extends ChangeNotifier {
  ReportLibraryController({required this.store, required this.center}) {
    center.addListener(_followOpened);
  }

  final ReportLibraryStore store;
  final ReportsCenterController center;

  ReportLibrary _library = const ReportLibrary();
  bool _loaded = false;
  bool _disposed = false;
  String? _openId;

  /// تقارير فُتحت مرة: عرضها الافتراضي لا يُعاد فوق ما غيّره المستخدم.
  final Set<String> _seen = {};

  ReportLibrary get library => _library;
  bool get isLoaded => _loaded;

  SavedReportView? view(String key) =>
      _library.views.where((v) => v.key == key).firstOrNull;

  /// اسم مفتاح مفضلة أو أخيرة؛ `null` حين لا يراه المستخدم.
  String? titleOf(String key) {
    final saved = view(key);
    if (saved != null) return '${saved.name} — ${reportTitle(saved.reportId)}';
    return center.reports.any((r) => r.id == key) ? reportTitle(key) : null;
  }

  String reportTitle(String reportId) =>
      center.registry.report(reportId)?.title() ?? reportId;

  Future<String?> load() => _guard(() async {
        await _reload();
        _loaded = true;
        _applyDefault();
      });

  /// والعرض المفتوح يأخذ إصداره الجديد: تعديله بإصدار قديم يُرفض كل مرة.
  Future<void> _reload() async {
    _library = await store.load();
    final saved = center.current?.saved;
    if (saved != null) center.setSavedView(view(saved.key));
  }

  // ── الفتح ────────────────────────────────────────────────────────────────

  /// يفتح تقريراً أو عرضاً من المفضلة أو الأخيرة. العرض المحفوظ يُنفَّذ فوراً:
  /// اختياره طلب صريح لنتيجته.
  void open(String key) {
    final saved = view(key);
    if (saved == null) return center.open(key);
    _seen.add(saved.reportId);
    // العرض هو ما يُسجَّل في الأخيرة، لا تقريره معه.
    _openId = saved.reportId;
    if (center.registry.report(saved.reportId)?.isCustom ?? false) {
      center.openCustom(saved.reportId, saved.config);
    } else {
      center.open(saved.reportId);
    }
    center.applyView(saved);
    if (center.current?.saved != saved) return;
    unawaited(center.run());
    _remember(saved.key);
  }

  void _followOpened() {
    final id = center.current?.definition.id;
    if (id == _openId) return;
    _openId = id;
    // تقرير المصمم قبل حفظه لا مفتاح له في الأخيرة.
    if (id == null || center.current!.definition.isCustom) return;
    _applyDefault();
    _remember(id);
  }

  /// العرض الافتراضي يضبط الفلاتر والأعمدة ولا يستعلم.
  void _applyDefault() {
    final session = center.current;
    if (!_loaded || session == null) return;
    if (!_seen.add(session.definition.id) || session.applied != null) return;
    final chosen = _library.views
        .where((v) => v.isDefault && v.reportId == session.definition.id)
        .firstOrNull;
    if (chosen != null) center.applyView(chosen);
  }

  void _remember(String key) {
    _library = _copy(recent: [
      key,
      for (final k in _library.recent)
        if (k != key) k,
    ].take(10).toList());
    _changed();
    // تعذر تسجيله لا يمنع التقرير ولا يُقاطع به المستخدم.
    unawaited(store.markOpened(key).catchError((Object error, StackTrace stack) {
      AppLogger.instance.error('تعذر تسجيل آخر تقرير مفتوح', error, stack);
    }));
  }

  // ── المفضلة ──────────────────────────────────────────────────────────────

  Future<String?> toggleFavorite(String key) async {
    final before = _library.favorites;
    final favorite = !before.contains(key);
    _library = _copy(favorites: [
      for (final k in before)
        if (k != key) k,
      if (favorite) key,
    ]);
    _changed();
    final failure =
        await _guard(() => store.setFavorite(key, favorite: favorite));
    if (failure != null) {
      _library = _copy(favorites: before);
      _changed();
    }
    return failure;
  }

  // ── العروض ───────────────────────────────────────────────────────────────

  Future<String?> save(ReportViewDraft draft) => _guard(() async {
        final saved = await store.saveView(draft);
        if (center.current?.definition.id == saved.reportId) {
          center.setSavedView(saved);
        }
        await _reload();
      });

  Future<String?> delete(SavedReportView view) => _guard(() async {
        await store.deleteView(view.id, version: view.version);
        await _reload();
      });

  Future<String?> _guard(Future<void> Function() action) async {
    try {
      await action();
      _changed();
      return null;
    } on ReportLibraryRejected catch (rejected) {
      // القائمة هنا قديمة: عُدّل العرض أو حُذف من جهاز آخر.
      if (rejected.issue == ReportLibraryIssue.viewConflict ||
          rejected.issue == ReportLibraryIssue.viewNotFound) {
        await _refreshQuietly();
      }
      return rejected.message;
    } on ReportRejected catch (rejected) {
      return ReportsCenterController.failureText(rejected);
    } catch (error, stack) {
      AppLogger.instance.error('فشل طلب مكتبة التقارير', error, stack);
      return tr('تعذر الوصول إلى المفضلة والعروض المحفوظة. تحقق من الاتصال ثم أعد المحاولة.');
    }
  }

  Future<void> _refreshQuietly() async {
    try {
      await _reload();
      _changed();
    } catch (error, stack) {
      AppLogger.instance.error('تعذر تحديث مكتبة التقارير', error, stack);
    }
  }

  ReportLibrary _copy({List<String>? favorites, List<String>? recent}) =>
      ReportLibrary(
        favorites: favorites ?? _library.favorites,
        recent: recent ?? _library.recent,
        views: _library.views,
        shareBranches: _library.shareBranches,
        canShareWithAll: _library.canShareWithAll,
      );

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    center.removeListener(_followOpened);
    super.dispose();
  }
}
