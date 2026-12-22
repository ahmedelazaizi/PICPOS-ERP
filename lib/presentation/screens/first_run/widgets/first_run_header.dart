// ترويسةُ المعالج: شعارُ PicPos وعنوانُ «إعداد النسخة» ومسارُ الجهاز وعدّادُ
// الخطوة وزرُّ الدليل، وتحتها شريطُ تقدّمٍ رفيعٌ (2.5px) ملتصقٌ بالخطّ الشعريّ.
import 'package:flutter/material.dart';

import '../../../../core/config/brand.dart';
import '../../../../core/i18n/tr.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/first_run/first_run_path.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../first_run_guide_dialog.dart';
import '../first_run_texts.dart';

class FirstRunHeader extends StatelessWidget {
  const FirstRunHeader({
    super.key,
    required this.index,
    required this.total,
    required this.path,
  });

  final int index;
  final int total;
  final FirstRunPath path;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
          color: context.picposCard,
          child: Row(
            children: [
              _Logo(dark: context.picposIsDark),
              const SizedBox(width: 14),
              Container(width: 1, height: 22, color: context.picposHairline),
              const SizedBox(width: 14),
              Text(
                tr('إعداد النسخة'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: context.picposText,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  firstRunPathTitle(path),
                  key: const Key('first_run_header_path'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.picposMuted, fontSize: 13),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                tr('{p0} من {p1}', {'p0': index + 1, 'p1': total}),
                key: const Key('first_run_step_counter'),
                style: TextStyle(color: context.picposMuted, fontSize: 13),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const Key('first_run_guide'),
                tooltip: tr('دليل الإعداد'),
                onPressed: () => showFirstRunGuide(context),
                icon: Icon(Icons.help_outline, color: context.picposBrandInk),
              ),
            ],
          ),
        ),
        Semantics(
          label: tr('التقدم'),
          value: '${index + 1}/$total',
          child: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.picposHairline)),
            ),
            child: LinearProgressIndicator(
              key: const Key('first_run_progress'),
              value: (index + 1) / total,
              minHeight: 2.5,
              backgroundColor: Colors.transparent,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    );
  }
}

/// الشعارُ بحروفه الكحليّة: في الداكن يُوضَع على لوحٍ أبيضَ مدوَّرٍ صغيرٍ كي لا
/// تختفي حروفه على الترويسة الداكنة؛ وفي الفاتح يبقى كما هو بلا لوح.
class _Logo extends StatelessWidget {
  const _Logo({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      Brand.logoAsset,
      key: const Key('first_run_logo'),
      height: 30,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const SizedBox(height: 30),
    );
    if (!dark) return image;
    return Container(
      key: const Key('first_run_logo_plate'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white, // dark-ok: لوحٌ أبيضُ ثابتٌ خلف شعارٍ كحليِّ الحروف
        borderRadius: BorderRadius.circular(8),
      ),
      child: image,
    );
  }
}
