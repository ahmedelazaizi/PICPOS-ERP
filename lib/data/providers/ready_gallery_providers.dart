// وصلُ معرض القوالب الجاهزة بالقاعدة: الفهرسُ ⇐ مصغَّراتٌ ⇐ تثبيتٌ وتفعيل.
//
// المصغَّرةُ تمرّ بنفس سلسلة مكتبة النماذج (`buildTemplateThumbnail`) على
// صفوفٍ في الذاكرة من ملفّ التصميم — فلا يُكتب شيءٌ في القاعدة قبل «استخدم».

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/picpos_template_card.dart';
import '../../domain/models/ready_gallery.dart';
import '../database/database.dart';
import '../database/ready_catalog.dart';
import '../database/ready_catalog_deployment.dart';
import '../database/ready_design_rows.dart';
import '../database/ready_template_deployment.dart';
import 'providers.dart' show databaseProvider;
import 'template_library_providers.dart';

Future<String> _bundleAsset(String file) =>
    rootBundle.loadString('assets/invoice_templates/$file');

class DbReadyGalleryService implements ReadyGalleryService {
  DbReadyGalleryService(this._db, {ReadyAssetLoader? loadAsset})
    : _load = loadAsset ?? _bundleAsset;

  final AppDatabase _db;
  final ReadyAssetLoader _load;

  /// المصغَّرةُ تتبع (المعرِّف، الإصدار) — فهي لا تتغيّر بتثبيتٍ ولا تفعيل.
  static final _thumbnails = <String, TemplateThumbnail>{};

  Future<List<ReadyCatalogEntry>> _catalog() async =>
      parseReadyCatalog(await _load(kReadyCatalogFile));

  @override
  Future<List<ReadyDesign>> designs() async {
    final installed = await _db.readyInstalledTemplateIds();
    return [
      for (final e in await _catalog())
        ReadyDesign(
          id: e.id,
          name: e.name,
          paper: e.paper,
          style: e.style,
          styleName: e.styleName,
          documentType: e.documentType,
          thumbnail: await _thumbnail(e),
          installedTemplateId: installed[e.id],
        ),
    ];
  }

  Future<TemplateThumbnail> _thumbnail(ReadyCatalogEntry e) async {
    final key = '${e.id}@${e.revision}';
    final cached = _thumbnails[key];
    if (cached != null) return cached;
    final rows = readyDesignRows(await _load(e.file));
    return _thumbnails[key] = buildTemplateThumbnail(
      rows.template,
      rows.elements,
      rows.tableSettings,
    );
  }

  @override
  Future<int> install(String designId) async {
    final entry = (await _catalog()).firstWhere((e) => e.id == designId);
    return _db.installReadyDesign(entry, loadAsset: _load);
  }

  @override
  Future<int> activate({
    required int templateId,
    required String documentType,
  }) async {
    final cancelled = await _db.activateBinding(
      templateId: templateId,
      documentType: documentType,
      locale: 'ar',
    );
    return cancelled.length;
  }
}

final readyGalleryServiceProvider = Provider<ReadyGalleryService>(
  (ref) => DbReadyGalleryService(ref.watch(databaseProvider)),
);

/// تصاميمُ المعرض — تُعاد قراءتُها بعد كلِّ كتابةٍ في المكتبة.
final readyDesignsProvider = FutureProvider.autoDispose<List<ReadyDesign>>((
  ref,
) {
  ref.watch(templateLibraryRefreshProvider);
  return ref.watch(readyGalleryServiceProvider).designs();
});
