// فهرسُ القوالب الجاهزة المولَّدة (`assets/invoice_templates/ready/index.json`)
// وسجلُّ تثبيتها في `app_settings` — بلا تغيير مخطَّط.

import 'dart:convert';

/// مسارُ الفهرس تحت `assets/invoice_templates/`.
const kReadyCatalogFile = 'ready/index.json';

/// مفتاحُ سجلّ التثبيت: `{designId: {templateId, revision, fingerprint}}`.
const kReadyTemplatesInstalledKey = 'ready_templates_installed';

/// تصميمٌ واحدٌ في الفهرس.
class ReadyCatalogEntry {
  const ReadyCatalogEntry({
    required this.id,
    required this.revision,
    required this.file,
    required this.name,
    required this.type,
    required this.category,
    required this.documentType,
    required this.paper,
    required this.paperWidth,
    required this.style,
    required this.styleName,
    required this.autoInstall,
  });

  factory ReadyCatalogEntry.fromJson(Map<String, dynamic> json) =>
      ReadyCatalogEntry(
        id: json['id'] as String,
        revision: json['revision'] as int,
        file: json['file'] as String,
        name: json['name'] as String,
        type: json['type'] as String,
        category: json['category'] as String,
        documentType: json['documentType'] as String,
        paper: json['paper'] as String,
        paperWidth: (json['paperWidth'] as num).toDouble(),
        style: json['style'] as String,
        styleName: json['styleName'] as String,
        autoInstall: json['autoInstall'] as bool? ?? false,
      );

  final String id;
  final int revision;

  /// نسبةً إلى `assets/invoice_templates/`.
  final String file;
  final String name;
  final String type;
  final String category;
  final String documentType;

  /// `A4` أو `80mm`.
  final String paper;
  final double paperWidth;
  final String style;
  final String styleName;

  /// يُثبَّت آلياً حين لا قالبَ لهذه الورقة والفئة.
  final bool autoInstall;

  /// هل قالبٌ بهذا [type] و[category] و[width] يخدم **مستندَ هذا التصميم على
  /// ورقته** أصلاً؟ فاتورةُ المبيعات تُطبع اليوم بقالب `invoice` على A4 وبقالب
  /// `receipt` على الحراريّ (‏`TemplateResolver.documentContexts`) — فكلاهما
  /// «قالبُها الخاصّ» ولا يُزاحَم بتثبيتٍ آليّ.
  bool servesSameDocument(String type, String category, double width) =>
      this.type == type &&
      (paperWidth - width).abs() < 0.01 &&
      (this.category == category ||
          (this.category == 'invoice' && category == 'receipt'));
}

/// يقرأ الفهرس. فهرسٌ تالفٌ يرمي — والمنادي يلتقط.
List<ReadyCatalogEntry> parseReadyCatalog(String raw) {
  final data = jsonDecode(raw) as Map<String, dynamic>;
  return [
    for (final d in data['designs'] as List<dynamic>)
      ReadyCatalogEntry.fromJson(d as Map<String, dynamic>),
  ];
}

/// ما سُجِّل عن تصميمٍ ثُبّت: القالبُ الناتج وإصدارُه وبصمتُه عند التثبيت.
class ReadyInstallRecord {
  const ReadyInstallRecord({
    required this.templateId,
    required this.revision,
    required this.fingerprint,
  });

  factory ReadyInstallRecord.fromJson(Map<String, dynamic> json) =>
      ReadyInstallRecord(
        templateId: json['templateId'] as int,
        revision: json['revision'] as int,
        fingerprint: json['fingerprint'] as String,
      );

  final int templateId;
  final int revision;
  final String fingerprint;

  Map<String, Object> toJson() => {
    'templateId': templateId,
    'revision': revision,
    'fingerprint': fingerprint,
  };
}

/// سجلٌّ تالفٌ أو غائبٌ يُقرأ فارغاً — لا يوقف الإقلاع.
Map<String, ReadyInstallRecord> parseReadyInstallRegistry(String? raw) {
  if (raw == null || raw.trim().isEmpty) return {};
  try {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return {
      for (final e in data.entries)
        e.key: ReadyInstallRecord.fromJson(e.value as Map<String, dynamic>),
    };
  } catch (_) {
    return {};
  }
}

String encodeReadyInstallRegistry(Map<String, ReadyInstallRecord> registry) =>
    jsonEncode({for (final e in registry.entries) e.key: e.value.toJson()});
