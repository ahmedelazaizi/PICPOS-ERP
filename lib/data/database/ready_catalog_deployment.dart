// نشرُ القوالب الجاهزة المولَّدة (فهرس `ready/index.json`) — بلا لمس عملِ مستخدم.
//
// ── القواعد ───────────────────────────────────────────────────────────────
// ١. **لا استبدالَ لقالبٍ موجود.** القوالبُ المبذورةُ القديمةُ لا يلمسها هذا
//    الملفّ؛ التصاميمُ الجديدةُ تُضاف بجانبها.
// ٢. **التثبيتُ الآليُّ واحدٌ لكلِّ (نوع، فئة، عرض ورق)** وفقط حين لا قالبَ
//    فعّالَ لتلك المجموعة ولا قالبَ محسومٌ للمستند. يُنشأ بلا رابطات، ويُعلَّم
//    افتراضياً فقط إن لم يكن للنوع والفئة افتراضيٌّ — فلا يتغيّر ما يُطبع اليوم.
// ٣. **الإصدارُ الجديد** يستبدل المحتوى في مكانه إن كانت بصمةُ القالب الحاليّ
//    تساوي المسجَّلة عند التثبيت؛ وإلا يُضاف «… — إصدار N» بجانبه وتبقى نسختُه.
// ٤. **ما حذفه المستخدمُ لا يعود**: سجلٌّ بلا قالبٍ في القاعدة ⇒ لا شيء.
// ٥. ما عدا ذلك يُثبَّت عند الطلب من «معرض القوالب الجاهزة».

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../../domain/models/ready_gallery.dart' show ReadyThemeChoice;
import '../../services/printing/template_resolver.dart';
import 'database.dart';
import 'ready_catalog.dart';
import 'ready_design_theme.dart';
import 'ready_template_deployment.dart';

/// حصيلةُ تشغيلٍ واحد — للسجلّ والاختبار.
class ReadyCatalogReport {
  final List<String> installed = [];
  final List<String> upgraded = [];
  final List<String> copied = [];
  final List<String> failed = [];

  bool get changed =>
      installed.isNotEmpty || upgraded.isNotEmpty || copied.isNotEmpty;

  @override
  String toString() =>
      'installed=$installed upgraded=$upgraded copied=$copied failed=$failed';
}

Future<String> _bundleAsset(String file) =>
    rootBundle.loadString('assets/invoice_templates/$file');

extension ReadyCatalogDeployment on AppDatabase {
  /// متعادلةٌ ولا ترمي أبداً — تُنادى من [deployReadyTemplates] كلَّ إقلاع.
  Future<ReadyCatalogReport> deployReadyCatalog({
    ReadyAssetLoader? loadAsset,
  }) async {
    final report = ReadyCatalogReport();
    final load = loadAsset ?? _bundleAsset;
    try {
      // قاعدةٌ لم تُبذر بعد: البذرةُ صاحبةُ أوّل تعبئة.
      if ((await getAllTemplates()).isEmpty) return report;
      final entries = parseReadyCatalog(await load(kReadyCatalogFile));
      final registry = await readReadyInstallRegistry();
      var dirty = false;
      for (final entry in entries) {
        try {
          dirty = await _syncEntry(entry, registry, load, report) || dirty;
        } catch (e) {
          report.failed.add('${entry.id}: $e');
        }
      }
      if (dirty) await _writeRegistry(registry);
    } catch (e) {
      report.failed.add('$e');
    }
    return report;
  }

  Future<Map<String, ReadyInstallRecord>> readReadyInstallRegistry() async =>
      parseReadyInstallRegistry(
        await getSettingValue(kReadyTemplatesInstalledKey),
      );

  /// تصميمٌ ← معرِّفُ قالبه الحيّ. من حُذف قالبُه لا يظهر هنا.
  Future<Map<String, int>> readyInstalledTemplateIds() async {
    final alive = {for (final t in await getAllTemplates()) t.id};
    return {
      for (final e in (await readReadyInstallRegistry()).entries)
        if (alive.contains(e.value.templateId)) e.key: e.value.templateId,
    };
  }

  /// يثبّت نسخةً من تصميمٍ **بلا رابطات** ويسجّلها. مُعادٌ آمن: تصميمٌ
  /// مثبَّتٌ قالبُه حيٌّ يُرجَع معرِّفُه ولا تُنشأ نسخةٌ ثانية.
  Future<int> installReadyDesign(
    ReadyCatalogEntry entry, {
    ReadyAssetLoader? loadAsset,
    ReadyThemeChoice? choice,
  }) async {
    final registry = await readReadyInstallRegistry();
    final existing = registry[entry.id];
    if (existing != null &&
        await getTemplateById(existing.templateId) != null) {
      return existing.templateId;
    }
    final asset = await (loadAsset ?? _bundleAsset)(entry.file);
    final id = await _importDesign(applyReadyThemeChoice(asset, choice));
    registry[entry.id] = await _recordFor(entry, id);
    await _writeRegistry(registry);
    return id;
  }

  Future<bool> _syncEntry(
    ReadyCatalogEntry entry,
    Map<String, ReadyInstallRecord> registry,
    ReadyAssetLoader load,
    ReadyCatalogReport report,
  ) async {
    final record = registry[entry.id];
    if (record == null) return _autoInstall(entry, registry, load, report);
    if (record.revision >= entry.revision) return false;
    // قالبٌ حذفه المستخدم: لا يعود.
    if (await getTemplateById(record.templateId) == null) return false;

    final asset = await load(entry.file);
    if (await _snapshotOf(record.templateId) == record.fingerprint) {
      await replaceTemplateContentFromJson(record.templateId, asset);
      registry[entry.id] = await _recordFor(entry, record.templateId);
      report.upgraded.add('${record.templateId}:${entry.id}');
    } else {
      final name = '${entry.name} — إصدار ${entry.revision}';
      final id = await _importDesign(asset, name: name);
      registry[entry.id] = await _recordFor(entry, id);
      report.copied.add(name);
    }
    return true;
  }

  Future<bool> _autoInstall(
    ReadyCatalogEntry entry,
    Map<String, ReadyInstallRecord> registry,
    ReadyAssetLoader load,
    ReadyCatalogReport report,
  ) async {
    if (!entry.autoInstall || await _groupHasActiveTemplate(entry)) {
      return false;
    }
    final asset = await load(entry.file);
    final id = await _importDesign(
      asset,
      asDefault: !await _categoryHasDefault(entry),
    );
    registry[entry.id] = await _recordFor(entry, id);
    report.installed.add(entry.id);
    return true;
  }

  /// هل للمجموعة قالبٌ فعّال، أو يحسم الحاسمُ قالباً للمستند أصلاً؟
  Future<bool> _groupHasActiveTemplate(ReadyCatalogEntry entry) async {
    final templates = await getAllTemplates();
    final own = templates.any(
      (t) =>
          t.isActive &&
          entry.servesSameDocument(t.type, t.templateCategory, t.paperWidth),
    );
    if (own) return true;
    final context = TemplateResolver.documentContexts[entry.documentType];
    if (context == null || context.type != entry.type) return false;
    final resolution = await resolveTemplateFor(
      documentType: entry.documentType,
      category: context.category,
      paperType: context.type,
      locale: 'ar',
    );
    return resolution.templateId != null;
  }

  Future<bool> _categoryHasDefault(ReadyCatalogEntry entry) async {
    try {
      return await getDefaultTemplateByCategory(entry.type, entry.category) !=
          null;
    } catch (_) {
      return true; // افتراضيّان مكسوران: لا نضيف ثالثاً.
    }
  }

  Future<int> _importDesign(
    String asset, {
    String? name,
    bool asDefault = false,
  }) async {
    final data = jsonDecode(asset) as Map<String, dynamic>;
    data['isDefault'] = asDefault;
    if (name != null) data['name'] = name;
    return importTemplateFromJson(jsonEncode(data));
  }

  Future<String> _snapshotOf(int templateId) async {
    final d = await getTemplateWithData(templateId);
    if (d == null) throw StateError('template $templateId vanished');
    return readyTemplateSnapshotFingerprint(
      d.template,
      d.elements,
      d.tableSettings,
    );
  }

  Future<ReadyInstallRecord> _recordFor(
    ReadyCatalogEntry entry,
    int templateId,
  ) async => ReadyInstallRecord(
    templateId: templateId,
    revision: entry.revision,
    fingerprint: await _snapshotOf(templateId),
  );

  Future<void> _writeRegistry(Map<String, ReadyInstallRecord> registry) =>
      setSetting(
        kReadyTemplatesInstalledKey,
        encodeReadyInstallRegistry(registry),
      );
}
