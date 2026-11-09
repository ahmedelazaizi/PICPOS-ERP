// منتقي لون القالب — ثمانيةُ ألوانٍ منتقاة + حقلُ HEX مخصَّص، ومعاينةٌ مصغّرةٌ،
// وللحراريّ تنبيهٌ وخيارُ «تدرّج رمادي». يُستعمل في المحرّر وفي معرض القوالب.

import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/printing/template_theme.dart';
import '../../domain/printing/template_theme_palette.dart';
import 'picpos_surface.dart';

String _swatchName(String key) => switch (key) {
  'تركوازي' => tr('تركوازي'),
  'كحلي' => tr('كحلي'),
  'أزرق ملكي' => tr('أزرق ملكي'),
  'أخضر' => tr('أخضر'),
  'عنّابي' => tr('عنّابي'),
  'برتقالي' => tr('برتقالي'),
  'بنفسجي' => tr('بنفسجي'),
  'فحمي' => tr('فحمي'),
  _ => key,
};

Color _color(String hex) =>
    Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

class TemplateThemePicker extends StatefulWidget {
  const TemplateThemePicker({
    super.key,
    required this.accent,
    required this.onAccent,
    this.grayscale = false,
    this.thermal = false,
    this.onGrayscale,
    this.showDefault = false,
    this.showHex = true,
  });

  /// حقلُ اللون المخصَّص (يُخفى في صفّ المعرض المضغوط).
  final bool showHex;

  /// اللونُ الحاليّ `#RRGGBB`، أو `null` ⇒ ألوانُ التصميم الافتراضيّة.
  final String? accent;
  final ValueChanged<String?> onAccent;

  /// حراريّ: يُظهر التنبيهَ وخيارَ التدرّج الرمادي.
  final bool thermal;
  final bool grayscale;
  final ValueChanged<bool>? onGrayscale;

  /// يُظهر زرَّ «الافتراضي» (المعرض) — وهو لونُ التصميم الأصليّ.
  final bool showDefault;

  @override
  State<TemplateThemePicker> createState() => _TemplateThemePickerState();
}

class _TemplateThemePickerState extends State<TemplateThemePicker> {
  final _hex = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _hex.text = widget.accent ?? '';
  }

  @override
  void didUpdateWidget(TemplateThemePicker old) {
    super.didUpdateWidget(old);
    if (old.accent != widget.accent && widget.accent != null) {
      _hex.text = widget.accent!;
      _error = null;
    }
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _submitHex() {
    final hex = normalizeHex(_hex.text);
    if (hex == null) {
      setState(() => _error = tr('لون غير صالح — اكتب ست خانات مثل #1E3A5F'));
      return;
    }
    setState(() => _error = null);
    widget.onAccent(hex);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.accent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (widget.showDefault)
              Tooltip(
                message: tr('الافتراضي'),
                child: InkWell(
                  key: const Key('theme-default'),
                  onTap: () => widget.onAccent(null),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: current == null
                            ? AppColors.primary
                            : context.picposHairline,
                        width: current == null ? 3 : 1,
                      ),
                    ),
                    child: Icon(
                      Icons.format_color_reset,
                      size: 14,
                      color: context.picposMuted,
                    ),
                  ),
                ),
              ),
            for (final s in kThemePalette)
              _Swatch(
                key: Key('theme-swatch-${s.hex}'),
                hex: s.hex,
                name: _swatchName(s.name),
                selected: current == s.hex,
                onTap: () => widget.onAccent(s.hex),
              ),
          ],
        ),
        if (widget.showHex) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: 150,
                child: TextField(
                  key: const Key('theme-hex-field'),
                  controller: _hex,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: tr('لون مخصّص (HEX)'),
                    hintText: '#1E3A5F',
                    errorText: _error,
                  ),
                  onSubmitted: (_) => _submitHex(),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const Key('theme-hex-apply'),
                onPressed: _submitHex,
                child: Text(tr('تطبيق')),
              ),
            ],
          ),
        ],
        if (widget.thermal) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                tr('يُنصح بالأسود/الرمادي على الطابعات الحرارية'),
                key: const Key('theme-thermal-note'),
                style: TextStyle(fontSize: 11.5, color: context.picposMuted),
              ),
              SizedBox(
                width: 150,
                child: CheckboxListTile(
                  key: const Key('theme-grayscale'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: widget.grayscale,
                  title: Text(tr('تدرّج رمادي')),
                  onChanged: widget.onGrayscale == null
                      ? null
                      : (v) => widget.onGrayscale!(v ?? false),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.hex,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String hex;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: name,
    child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: _color(hex),
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? AppColors.primary : context.picposHairline,
            width: selected ? 3 : 1,
          ),
        ),
        child: selected
            ? Icon(Icons.check, size: 16, color: _color(contrastingInk(hex)))
            : null,
      ),
    ),
  );
}
