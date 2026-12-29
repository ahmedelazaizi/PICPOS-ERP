import '../../../domain/reporting/reporting.dart';
import 'remote_report_center.dart';
import 'report_wire.dart';

/// صيغة المفضلة والعروض بين الرئيسي وأجهزته. لا يُقرأ من الجهاز مالك ولا
/// مستخدم: الهوية من الجلسة.
abstract final class ReportLibraryWire {
  static const String loadPath = '/api/reports/library';
  static const String favoritePath = '/api/reports/library/favorite';
  static const String openedPath = '/api/reports/library/opened';
  static const String savePath = '/api/reports/views/save';
  static const String deletePath = '/api/reports/views/delete';
  static const String rejectedCode = 'report_library_rejected';

  static Map<String, Object?> library(ReportLibrary l) => {
        'favorites': l.favorites,
        'recent': l.recent,
        'views': [for (final v in l.views) view(v)],
        'share_branches': [
          for (final MapEntry(:key, :value) in l.shareBranches.entries)
            {'id': key, 'name': value},
        ],
        'share_all': l.canShareWithAll,
      };

  static ReportLibrary libraryFrom(Map<String, Object?> json) => ReportLibrary(
        favorites: List<String>.from(json['favorites'] as List),
        recent: List<String>.from(json['recent'] as List),
        views: [
          for (final v in json['views'] as List<Object?>)
            viewFrom(v as Map<String, Object?>),
        ],
        shareBranches: {
          for (final b in json['share_branches'] as List<Object?>)
            if (b case {'id': final int id, 'name': final String name})
              id: name,
        },
        canShareWithAll: json['share_all'] == true,
      );

  static Map<String, Object?> view(SavedReportView v) => {
        'id': v.id,
        'report': v.reportId,
        'name': v.name,
        'config': v.config.encode(),
        'version': v.version,
        'visibility': v.visibility.name,
        'branch': ?v.branchId,
        'default': v.isDefault,
        'mine': v.isMine,
        'owner': ?v.ownerName,
      };

  static SavedReportView viewFrom(Map<String, Object?> json) => SavedReportView(
        id: json['id'] as String,
        reportId: json['report'] as String,
        name: json['name'] as String,
        config: ReportViewConfig.decode(json['config'] as String),
        version: json['version'] as int,
        visibility:
            ReportViewVisibility.values.byName(json['visibility'] as String),
        branchId: json['branch'] as int?,
        isDefault: json['default'] == true,
        isMine: json['mine'] == true,
        ownerName: json['owner'] as String?,
      );

  static Map<String, Object?> draft(ReportViewDraft d) => {
        'id': ?d.id,
        'version': d.version,
        'report': d.reportId,
        'name': d.name,
        'config': d.config.encode(),
        'visibility': d.visibility.name,
        'branch': ?d.branchId,
        'default': d.isDefault,
      };

  /// يرمي [FormatException] لأي حقل بنوع خاطئ.
  static ReportViewDraft draftFrom(Map<String, Object?> json) {
    if (json
        case {
          'report': final String report,
          'name': final String name,
          'config': final String config,
          'version': final int version,
          'visibility': final String visibility,
        }) {
      return ReportViewDraft(
        id: _optional<String>(json, 'id'),
        version: version,
        reportId: report,
        name: name,
        config: ReportViewConfig.decode(config),
        visibility: ReportViewVisibility.values.asNameMap()[visibility] ??
            (throw const FormatException('visibility')),
        branchId: _optional<int>(json, 'branch'),
        isDefault: _optional<bool>(json, 'default') ?? false,
      );
    }
    throw const FormatException('view');
  }

  static String keyFrom(Map<String, Object?> json) => need<String>(json, 'key');

  static T need<T>(Map<String, Object?> json, String key) =>
      _optional<T>(json, key) ?? (throw FormatException(key));

  static T? _optional<T>(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is! T? ||
        value is String && value.length > ReportWire.maxTextLength) {
      throw FormatException(key);
    }
    return value;
  }

  static Map<String, Object?> rejection(ReportLibraryRejected r) => {
        'error': r.message,
        'code': rejectedCode,
        'issue': r.issue.name,
      };

  static ReportLibraryRejected? rejectionFrom(Map<String, Object?> json) {
    if (json['code'] != rejectedCode) return null;
    final issue = ReportLibraryIssue.values.asNameMap()[json['issue']];
    return issue == null ? null : ReportLibraryRejected(issue);
  }
}

/// مكتبة المستخدم على الجهاز الفرعي والمرآة والهاتف: كلها على الرئيسي، فيراها
/// من أي جهاز. ولا نسخة محلية ولا طابور.
class RemoteReportLibrary implements ReportLibraryStore {
  RemoteReportLibrary({ReportTransport? transport})
      : _send = transport ?? RemoteReportCenter.viaProxy;

  final ReportTransport _send;

  Future<Map<String, dynamic>> _call(
    String path, [
    Map<String, Object?> body = const {},
  ]) async {
    final (status, json) = await _send(path, body);
    if (status == 200) return json;
    throw ReportLibraryWire.rejectionFrom(json) ??
        RemoteReportCenter.failure(status, json);
  }

  @override
  Future<ReportLibrary> load() async =>
      ReportLibraryWire.libraryFrom(await _call(ReportLibraryWire.loadPath));

  @override
  Future<void> setFavorite(String key, {required bool favorite}) =>
      _call(ReportLibraryWire.favoritePath, {'key': key, 'favorite': favorite});

  @override
  Future<void> markOpened(String key) =>
      _call(ReportLibraryWire.openedPath, {'key': key});

  @override
  Future<SavedReportView> saveView(ReportViewDraft draft) async =>
      ReportLibraryWire.viewFrom((await _call(ReportLibraryWire.savePath,
          ReportLibraryWire.draft(draft)))['view'] as Map<String, Object?>);

  @override
  Future<void> deleteView(String id, {required int version}) =>
      _call(ReportLibraryWire.deletePath, {'id': id, 'version': version});
}
