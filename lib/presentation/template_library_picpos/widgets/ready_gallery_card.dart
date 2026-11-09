import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/ready_gallery.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'template_thumbnail_view.dart';

/// بطاقةُ تصميمٍ جاهزٍ في المعرض: مصغَّرةٌ واسمٌ وشارتا الورق والنمط
/// وزرّا «استخدم» / «استخدم وفعّل» — أو شارةُ «مُثبّت» لما ثُبّت.
/// الزرّان بعرض البطاقة كاملاً وبسطرٍ واحد كي لا ينكسر النص في البطاقة الضيّقة.
final ButtonStyle _buttonStyle = ButtonStyle(
  padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 8)),
  textStyle: WidgetStateProperty.all(
    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  ),
);

class ReadyGalleryCard extends StatelessWidget {
  const ReadyGalleryCard({
    super.key,
    required this.design,
    required this.busy,
    required this.onUse,
    required this.onUseAndActivate,
    required this.onActivate,
  });

  final ReadyDesign design;
  final bool busy;
  final VoidCallback onUse;
  final VoidCallback onUseAndActivate;
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) {
    final brand = context.picposBrandInk;
    return Container(
      decoration: BoxDecoration(
        color: context.picposCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.picposHairline),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: TemplateThumbnailView(thumbnail: design.thumbnail)),
          const SizedBox(height: 8),
          Text(
            design.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: context.picposText,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _Chip(
                key: Key('ready-paper-${design.id}'),
                text: design.paper,
                tone: brand,
              ),
              _Chip(
                key: Key('ready-style-${design.id}'),
                text: design.styleName,
                tone: context.picposMuted,
              ),
              if (design.installed)
                _Chip(
                  key: Key('ready-installed-${design.id}'),
                  text: tr('مُثبّت'),
                  tone: AppColors.success,
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (busy)
            const Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (design.installed)
            OutlinedButton(
              key: Key('ready-activate-${design.id}'),
              onPressed: onActivate,
              child: Text(tr('فعّل')),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 38,
                  child: FilledButton(
                    key: Key('ready-use-activate-${design.id}'),
                    onPressed: onUseAndActivate,
                    style: _buttonStyle,
                    child: Text(tr('استخدم وفعّل'), maxLines: 1),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 38,
                  child: OutlinedButton(
                    key: Key('ready-use-${design.id}'),
                    onPressed: onUse,
                    style: _buttonStyle,
                    child: Text(tr('استخدم'), maxLines: 1),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.text, required this.tone});

  final String text;
  final Color tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: tone.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: tone.withValues(alpha: 0.35)),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: tone),
    ),
  );
}
