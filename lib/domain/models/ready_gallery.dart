// معرضُ القوالب الجاهزة — نموذجٌ خالصٌ وعقدُ الخدمة.
//
// محلُّه `domain/models` لا `presentation/`: حارسُ `presentation_db_import_guard`
// يمنع ملفَّ عرضٍ جديداً من استيراد `data/database`، فالفهرسُ والسجلُّ يصلان
// الشاشةَ نموذجاً خالصاً والوصلُ في `data/providers/ready_gallery_providers`.

import 'picpos_template_card.dart';

/// تصميمٌ جاهزٌ كما يراه المعرض.
class ReadyDesign {
  const ReadyDesign({
    required this.id,
    required this.name,
    required this.paper,
    required this.style,
    required this.styleName,
    required this.documentType,
    required this.thumbnail,
    this.installedTemplateId,
  });

  final String id;
  final String name;

  /// `A4` أو `80mm`.
  final String paper;
  final String style;
  final String styleName;

  /// نوعُ المستند الذي يُفعَّل له: `sales_invoice`…
  final String documentType;
  final TemplateThumbnail thumbnail;

  /// قالبُ المكتبة الناتجُ عن التثبيت — `null` ما لم يُثبَّت (أو حُذف).
  final int? installedTemplateId;

  bool get installed => installedTemplateId != null;
}

/// ما يحتاجه المعرضُ من طبقة البيانات.
abstract class ReadyGalleryService {
  Future<List<ReadyDesign>> designs();

  /// يثبّت نسخةً **بلا رابطات** ويُرجع معرِّفَ القالب. مُعادٌ آمن.
  Future<int> install(String designId);

  /// يُفعِّل قالباً للمستند (كلُّ الفروع والطابعات · العربية) ويُرجع **عددَ
  /// الرابطات التي أُلغيت**.
  Future<int> activate({required int templateId, required String documentType});
}
