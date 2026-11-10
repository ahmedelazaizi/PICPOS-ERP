import 'template_document.dart';

/// حلُّ أدوارِ الثيم إلى ألوانٍ حرفيّةٍ قبل التخطيط والرسم.
extension TemplateThemeResolution on TemplateDocument {
  /// هل في المستند عنصرٌ أو جدولٌ يحمل دوراً؟
  bool get usesThemeRoles {
    final t = table;
    if (t != null &&
        [
          t.lineColorHex,
          t.headerBackgroundHex,
          t.headerTextHex,
          t.alternateRowHex,
        ].any(TemplateTheme.isRole)) {
      return true;
    }
    return bands.any((b) => b.elements.any(_elementUsesRole));
  }

  /// ما يستحقّ اختيارَ لونٍ للقالب: يحمل أدواراً أو ثيماً مخزَّناً.
  bool get isThemable => theme != null || usesThemeRoles;

  /// مستندٌ بألوانٍ حرفيّةٍ فقط. بلا أدوارٍ يعود [this] نفسُه — فالقوالبُ
  /// القديمةُ لا تتغيّر بتاتاً. وثيمٌ غائبٌ يعني ألوانَ التصميم الافتراضيّة.
  TemplateDocument resolveTheme() {
    if (!usesThemeRoles) return this;
    final t = theme ?? TemplateTheme.fallback;
    final table = this.table;
    return TemplateDocument(
      paper: paper,
      theme: theme,
      table: table?.copyWith(
        lineColorHex: t.resolve(table.lineColorHex),
        headerBackgroundHex: t.resolve(table.headerBackgroundHex, fill: true),
        headerTextHex: t.resolve(table.headerTextHex),
        alternateRowHex: t.resolve(table.alternateRowHex, fill: true),
      ),
      bands: [
        for (final b in bands)
          b.copyWith(
            elements: [for (final e in b.elements) _resolveElement(e, t)],
          ),
      ],
    );
  }
}

bool _elementUsesRole(TemplateElement e) =>
    TemplateTheme.isRole(e.colorHex) ||
    TemplateTheme.isRole(e.boxStyle.fillHex) ||
    TemplateTheme.isRole(e.boxStyle.borderHex);

TemplateElement _resolveElement(TemplateElement e, TemplateTheme t) {
  if (!_elementUsesRole(e)) return e;
  final box = e.boxStyle;
  return e.copyWith(
    colorHex: t.resolve(e.colorHex),
    boxStyle: ElementBoxStyle(
      fillHex: t.resolve(box.fillHex, fill: true),
      borderHex: t.resolve(box.borderHex),
      borderWidth: box.borderWidth,
      radiusMm: box.radiusMm,
      strokePt: box.strokePt,
      dash: box.dash,
      stack: box.stack,
      hideWhenZero: box.hideWhenZero,
      hideWhenEmpty: box.hideWhenEmpty,
      group: box.group,
    ),
  );
}
