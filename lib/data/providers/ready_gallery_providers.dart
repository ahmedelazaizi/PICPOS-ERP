// وصلُ معرض القوالب الجاهزة بالقاعدة: الفهرسُ ⇐ مصغَّراتٌ ⇐ تثبيتٌ وتفعيل.
//
// المصغَّرةُ تمرّ بنفس سلسلة مكتبة النماذج (`buildTemplateThumbnail`) على
// صفوفٍ في الذاكرة من ملفّ التصميم — فلا يُكتب شيءٌ في القاعدة قبل «استخدم».

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/picpos_template_card.dart';
import '../../domain/models/ready_gallery.dart';
import '../database/database.dart';
import '../database/ready_catalog.dart';
import '../database/ready_catalog_deployment.dart';
import '../database/ready_design_rows.dart';
import '../database/ready_design_theme.dart';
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
  /// ومعها اللونُ المختار — فتغيير اللون يُعيد رسمَ المصغَّرات فقط.
  static final _thumbnails = <String, (TemplateThumbnail, bool)>{};

  Future<List<ReadyCatalogEntry>> _catalog() async =>
      parseReadyCatalog(await _load(kReadyCatalogFile));

  @override
  Future<List<ReadyDesign>> designs({ReadyThemeChoice? choice}) async {
    final installed = await _db.readyInstalledTemplateIds();
    return [
      for (final e in await _catalog())
        await _design(e, choice, installed[e.id]),
    ];
  }

  Future<ReadyDesign> _design(
    ReadyCatalogEntry e,
    ReadyThemeChoice? choice,
    int? installedId,
  ) async {
    final (thumbnail, themable) = await _thumbnail(e, choice);
    return ReadyDesign(
      id: e.id,
      name: e.name,
      paper: e.paper,
      style: e.style,
      styleName: e.styleName,
      documentType: e.documentType,
      thumbnail: thumbnail,
      installedTemplateId: installedId,
      themable: themable,
    );
  }

  Future<(TemplateThumbnail, bool)> _thumbnail(
    ReadyCatalogEntry e,
    ReadyThemeChoice? choice,
  ) async {
    final key = '${e.id}@${e.revision}|${choice?.accent}|${choice?.grayscale}';
    final cached = _thumbnails[key];
    if (cached != null) return cached;
    final asset = await _load(e.file);
    final themable = readyDesignTheme(jsonDecode(asset)) != null;
    final rows = readyDesignRows(applyReadyThemeChoice(asset, choice));
    return _thumbnails[key] = (
      buildTemplateThumbnail(rows.template, rows.elements, rows.tableSettings),
      themable,
    );
  }

  @override
  Future<int> install(String designId, {ReadyThemeChoice? choice}) async {
    final entry = (await _catalog()).firstWhere((e) => e.id == designId);
    return _db.installReadyDesign(entry, loadAsset: _load, choice: choice);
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

/// تصاميمُ المعرض بلونٍ مختار — تُعاد قراءتُها بعد كلِّ كتابةٍ في المكتبة.
final readyDesignsProvider = FutureProvider.autoDispose
    .family<List<ReadyDesign>, ReadyThemeChoice>((ref, choice) {
      ref.watch(templateLibraryRefreshProvider);
      return ref.watch(readyGalleryServiceProvider).designs(choice: choice);
    });
