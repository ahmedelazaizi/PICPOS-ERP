import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';

/// حقل فلتر يُضغط فيفتح منتقيه: عنوان خافت فوق صندوق القيمة.
class ReportFieldBox extends StatelessWidget {
  const ReportFieldBox({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.isSet = false,
    this.required = false,
    this.invalid = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  /// فيه اختيار يضيّق النتائج، فيُميَّز عن «الكل».
  final bool isSet;
  final bool required;
  final bool invalid;

  @override
  Widget build(BuildContext context) {
    final edge = invalid
        ? context.picposInk(PicPosTone.bad)
        : isSet
            ? context.picposToneBorder(PicPosTone.brand)
            : context.picposHairline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ReportFieldLabel(label, required: required),
        const SizedBox(height: 2),
        Semantics(
          button: true,
          label: label,
          value: value,
          excludeSemantics: true,
          child: Material(
            color: context.picposField,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: edge),
            ),
            child: InkWell(
              onTap: onTap,
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontScale.bodySmall,
                          fontWeight: FontWeight.w700,
                          color: isSet
                              ? context.picposBrandInk
                              : context.picposText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(icon,
                        size: IconScale.small, color: context.picposMuted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class ReportFieldLabel extends StatelessWidget {
  const ReportFieldLabel(this.label, {super.key, this.required = false});

  final String label;
  final bool required;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(
          text: label,
          children: [
            if (required)
              TextSpan(
                text: ' *',
                style: TextStyle(color: context.picposInk(PicPosTone.bad)),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: FontScale.micro,
          height: 16 / 11,
          fontWeight: FontWeight.w700,
          color: context.picposMuted,
        ),
      );
}