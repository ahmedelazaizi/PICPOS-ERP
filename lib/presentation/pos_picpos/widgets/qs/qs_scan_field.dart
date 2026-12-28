// حقلُ المسح الكبير أعلى عمود الوسط: الرمزُ يسلك مسارَ المسح القائم، والاسمُ
// يرشّح الكتالوج أثناء الكتابة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../../data/providers/providers.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../pos/providers/pos_controller.dart';
import '../../../pos/widgets/pos_barcode_input.dart';
import '../../../widgets/permission_guard.dart';
import '../picpos_pos_text.dart';
import 'qs_tokens.dart';

/// اسمُ صنفٍ لا رمز: فيه حرفٌ عربيّ أو مسافة، أو حروفٌ لاتينيةٌ بلا رقم.
/// ورمزٌ مسجَّلٌ بهذا الشكل يُفحَص مطابقةً تامّةً قبل معاملته اسماً.
bool qsLooksLikeName(String input) {
  final text = input.trim();
  return RegExp(r'[\u0621-\u064A\u0671-\u06D3]|\S\s+\S').hasMatch(text) ||
      RegExp(r'^[A-Za-z]{2,}$').hasMatch(text);
}

/// نصٌّ تُحفظ مسافاتُه: اسمٌ فيه حرف. «123 456» رمزٌ مطبوعٌ بمسافةٍ لا اسم.
bool _keepsSpaces(String input) =>
    qsLooksLikeName(input) && RegExp(r'\p{L}', unicode: true).hasMatch(input);

class QsScanField extends ConsumerStatefulWidget {
  const QsScanField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    this.showCaption = true,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmitted;
  final bool showCaption;

  @override
  ConsumerState<QsScanField> createState() => _QsScanFieldState();
}

class _QsScanFieldState extends ConsumerState<QsScanField> {
  /// هل كتبنا ترشيحاً من هذا الحقل؟ فلا نمسح بحثَ حقل الكتالوج.
  bool _filtering = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_filter);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_filter);
    super.dispose();
  }

  void _filter() {
    final text = widget.controller.text.trim();
    final name = qsLooksLikeName(text);
    if (!name && !_filtering) return;
    _filtering = name;
    ref.read(posControllerProvider.notifier).setSearchQuery(name ? text : '');
  }

  @override
  Widget build(BuildContext context) {
    if (!(ref.watch(showBarcodeInPOSProvider).asData?.value ?? true)) {
      return const SizedBox.shrink();
    }
    final qs = QsTokens.of(context);
    return PermissionGuard(
      permission: PermissionCodes.posSearch,
      allowManagerOverride: true,
      actionName: tr('البحث بالباركود'),
      child: Container(
        key: const Key('qs_scan_field'),
        decoration: BoxDecoration(
          color: context.picposCard,
          border: Border.all(color: qs.blue, width: 2),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PosBarcodeInput(
              controller: widget.controller,
              focusNode: widget.focusNode,
              onSubmitted: widget.onSubmitted,
              isName: _keepsSpaces,
              contentPaddingV: 12,
              rowPaddingV: 4,
            ),
            if (widget.showCaption)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  tr('امسح الباركود أو اكتب اسم الصنف — Enter للإضافة إلى السلة'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PicPosText.l(context, 10),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
