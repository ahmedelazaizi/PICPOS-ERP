import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/app_toast.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_panel_groups.dart';

/// Standard form-based dialog for the UralCash ERP system.
/// Extends the logic of base forms with a more premium design.
abstract class AppFormDialog<T> extends ConsumerStatefulWidget {
  const AppFormDialog({super.key});
}

abstract class AppFormDialogState<T, W extends AppFormDialog<T>>
    extends ConsumerState<W> {
  // ── Template Methods ──

  String get dialogTitle;
  IconData get dialogIcon;
  Color get dialogIconColor => AppColors.primary;
  double get dialogWidth => 500;

  /// السطرُ الخافتُ تحت العنوان في غلاف PicPos (`PANELS[*].sub` في التصميم).
  ///
  /// `null` ⇒ بلا سطر.
  String? get dialogSubtitle => null;

  /// نصُّ زرِّ الحفظ في غلاف PicPos (`PANELS[*].save`).
  ///
  /// الافتراضُ `localizations.save`، ويُتجاوَز حين
  /// يعطي التصميمُ اسماً أدقّ («حفظ المستخدم» · «إنشاء الدور» · «حفظ الـPIN»).
  String? get dialogSaveLabel => null;

  Widget buildFormContent(BuildContext context, AppLocalizations localizations);

  /// مجموعاتُ الجسم في غلاف PicPos — لوحةُ التصميم بمجموعاتٍ معنونةٍ بدل
  /// قائمةِ حقولٍ عارية. قائمةٌ فارغةٌ ⇒ يبقى [buildFormContent] كما هو.
  ///
  /// ⚠️ **ومنها يُبنى الجسمُ وعمودُ الأرقام معاً** — مصدرٌ واحدٌ لا اثنان،
  /// فلا يستطيع العمودُ أن يعِد بمجموعةٍ لا وجودَ لها.
  ///
  /// وتُستدعى مرّةً واحدةً في كلّ بناء، فلا بأسَ بأن تُنشئ ودجتاتِها فيها.
  List<PicPosPanelGroup> buildPicposGroups(BuildContext context) => const [];

  Future<T> onSave();

  // ── Infrastructure ──

  bool isLoading = false;
  final formKey = GlobalKey<FormState>();
  final List<TextEditingController> _controllers = [];

  TextEditingController registerController([String? initialText]) {
    final ctrl = TextEditingController(text: initialText);
    _controllers.add(ctrl);
    return ctrl;
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (formKey.currentState?.validate() == false) return;

    setState(() => isLoading = true);
    try {
      final result = await onSave();
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) AppToast.show(context, '$e');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  /// غلافُ PicPos — `PicPosDialog` بدل `AlertDialog` المرسومةِ يدويّاً.
  ///
  /// ⚠️ **هذه أعلى رافعةٍ في تنسيق اللوحات**: ثلاثةَ عشرَ حواراً ترث هذه
  /// القاعدة، ومنها خمسٌ من لوحات التصميم مباشرةً — `pin` و`resetpw`
  /// و`access` (‏الفروعُ والمخازن) و`role` و`user`. فتنسيقُها هنا مرّةً
  /// واحدةً يُلبسها الهويّةَ كلَّها، وتنسيقُ كلٍّ على حدةٍ كان سيعني خمسَ
  /// نسخٍ تنحرف بأوّل تعديل — وهو عينُ ما بُني `PicPosDialog` ليمنعه.
  ///
  /// و`Form` باقٍ حولَ المحتوى: `formKey.currentState?.validate()` في
  /// [_handleSave] يقرأ منه، وإسقاطُه يجعل كلَّ تحقّقٍ من الحقول يمرّ صامتاً.
  Widget _buildPicposDialog(BuildContext context, AppLocalizations l) {
    final groups = buildPicposGroups(context);
    final content = groups.isEmpty
        ? buildFormContent(context, l)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: picposPanelBody(groups),
          );
    return PicPosDialog(
      icon: dialogIcon,
      accent: dialogIconColor,
      title: dialogTitle,
      subtitle: dialogSubtitle,
      width: dialogWidth < 660 ? 660 : dialogWidth,
      cancelLabel: l.cancel,
      onCancel: isLoading ? null : () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: dialogSaveLabel ?? l.save,
        icon: dialogIcon,
        busy: isLoading,
        onPressed: isLoading ? null : _handleSave,
      ),
      indexLabels: picposPanelLabels(groups),
      body: [
        Form(key: formKey, child: content),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return _buildPicposDialog(context, localizations);
  }
}
