import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/number_utils.dart';
import '../../picpos_shell/picpos_surface.dart';
// `ModifierGroupWithItems` يصل عبر البرميل الذي يُصدّره `providers.dart`،
// فاستيراد `data/database/database.dart` صار زائداً وأزيل.
import '../../../data/providers/providers.dart';
import '../../widgets/permission_guard.dart';
import '../../../domain/entities/selected_modifier.dart';
import '../providers/cart_controller.dart' show cartControllerProvider;
import 'configurator/configurator_footer.dart';

export '../../../domain/entities/selected_modifier.dart';

/// حصيلةُ الحوار: المعدِّلات المختارة + ملاحظةُ الكاشير اليدوية.
///
/// ⚠️ [note] **ليست** `CartItemEntity.note`. الأخيرُ نصٌّ مشتقٌّ يُبنى في
/// `composeCartItemNote` وحدَها من المعدِّلات + `itemNote`. مرِّرها إلى
/// `updateItemNote` ودعِ التركيبَ لها، وإلا محت المعدِّلات من المطبوع بينما
/// هي باقيةٌ في `item.modifiers` — والمطبخُ يحضّر الطلبَ غلط.
class ModifierSelectionResult {
  const ModifierSelectionResult(
      {required this.modifiers, this.note, this.quantity});

  final List<SelectedModifier> modifiers;
  final String? note;

  /// الكميةُ المختارةُ داخل النافذة؛ `null` حين لا تُعدَّل منها.
  final double? quantity;
}

/// عناصرُ [mg] كما توضَع على السطر حين تُختار. «إزالة مكونات» نصٌّ للمطبخ بلا
/// خصمِ سعر.
List<SelectedModifier> modifiersOf(ModifierGroupWithItems mg) {
  final removal = mg.group.type == 'removal';
  final option = removal ||
      mg.group.type == 'option' ||
      mg.items.every((item) => item.extraPrice <= 0);
  return [
    for (final item in mg.items)
      SelectedModifier(
        itemId: item.id,
        itemName: item.name,
        groupName: mg.group.name,
        extraPrice: removal ? 0 : item.extraPrice,
        isOption: option,
      ),
  ];
}

/// حقلُ ملاحظة الصنف — مستخرَجٌ كدالّةٍ مستقلّةٍ ليُقاس بلا قاعدة بيانات
/// (نفس نمط Task 6a/6b/7).
///
/// `allowManagerOverride` بلا `onGranted`: الحقلُ نصٌّ حرٌّ بلا زرٍّ واحدٍ
/// واضح — إضافةُ ملاحظةٍ كتابةٌ حقيقيةٌ على الصنف لا مجردَ عرض، فمن غير
/// الصلاحية يلزم تصريحُ مدير. والموافقةُ هنا **تفتح القفل** بدل أن تُشغّل
/// حفظاً فورياً، ثم يكتب الكاشير ويحفظ كأيّ مستخدمٍ مصرَّحٍ له. نفسُ
/// السيناريو الموثَّق في `permission_guard.dart` لحقلٍ بلا فعلٍ واحد.
@visibleForTesting
Widget buildItemNoteField({required TextEditingController controller}) {
  return PermissionGuard(
    permission: PermissionCodes.posNoteAdd,
    allowManagerOverride: true,
    actionName: tr('إضافة ملاحظة على الصنف'),
    child: TextField(
      controller: controller,
      style: const TextStyle(fontSize: FontScale.bodySmall),
      textInputAction: TextInputAction.done,
      decoration:  InputDecoration(
        isDense: true,
        prefixIcon: const Icon(
          PhosphorIconsBold.notepad,
          size: IconScale.small,
          color: AppColors.warning,
        ),
        labelText: tr('ملاحظة على الصنف'),
        hintText: tr('بدون بصل، سريع التحضير…'),
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// Large dialog for selecting product options and additions.
///
/// Options: choices without extra price (size, cooking level, etc.)
/// Additions: extras with price (extra cheese, toppings, etc.)
class ModifierSelectionDialog extends StatefulWidget {
  final String productName;
  final List<ModifierGroupWithItems> modifierGroups;

  /// المعدِّلاتُ المختارةُ سلفاً على السطر. فارغةٌ ⇒ تُنتقى افتراضياتُ
  /// المجموعات (`isDefault`). غيرُ فارغةٍ ⇒ تُستأنف الحالةُ كما هي، وإلا
  /// بدا للكاشير أن إعادةَ الفتح مسحت اختياراته.
  final List<SelectedModifier> initialSelection;

  /// يُظهر حقلَ ملاحظةِ الصنف داخل الحوار. مطفأٌ افتراضياً كي يبقى نداءُ
  /// [show] القديم كما هو حرفياً.
  final bool noteEnabled;
  final String? initialNote;

  /// سعرُ السطر قبل الإضافات؛ `null` ⇒ لا إجماليَّ حيّاً ولا سعرَ حجمٍ نهائيّاً.
  final double? unitPrice;
  final double quantity;
  final bool quantityAdjustable;

  const ModifierSelectionDialog({
    super.key,
    required this.productName,
    required this.modifierGroups,
    this.initialSelection = const [],
    this.noteEnabled = false,
    this.initialNote,
    this.unitPrice,
    this.quantity = 1,
    this.quantityAdjustable = false,
  });

  /// نافذةُ الإضافةِ من اللمس أو المسح: حجمٌ وإضافاتٌ وملاحظةٌ وكمية.
  static Future<ModifierSelectionResult?> showForEntry(
    BuildContext context, {
    required String productName,
    required List<ModifierGroupWithItems> modifierGroups,
    required double unitPrice,
    required double quantity,
    required bool weighed,
  }) =>
      showDialog<ModifierSelectionResult>(
        context: context,
        barrierDismissible: false,
        builder: (c) => ModifierSelectionDialog(
          productName: productName,
          modifierGroups: modifierGroups,
          noteEnabled: true,
          unitPrice: unitPrice,
          quantity: quantity,
          // وزنُ الميزان يُضرب فيه السعرُ ولا يُعدَّل من هنا.
          quantityAdjustable: !weighed,
        ),
      );

  /// Show the dialog and return selected modifiers
  static Future<List<SelectedModifier>?> show(
    BuildContext context, {
    required String productName,
    required List<ModifierGroupWithItems> modifierGroups,
  }) async {
    final result = await showDialog<ModifierSelectionResult>(
      context: context,
      barrierDismissible: false,
      builder: (c) => ModifierSelectionDialog(
        productName: productName,
        modifierGroups: modifierGroups,
      ),
    );
    return result?.modifiers;
  }

  /// يفتح الحوارَ لسطرِ سلّةٍ بعينه: يحمّل مجموعاتِ المنتج، ويستأنف
  /// الاختياراتِ والملاحظة، ويُرجع الاثنين معاً.
  ///
  /// ── لماذا التحميلُ هنا لا في `pos_picpos/` ────────────────────────────
  /// `getProductModifiers` تُرجع `ModifierGroupWithItems` وهو نوعٌ من
  /// `data/database`، و`presentation_db_import_guard` يمنع أيَّ ملفِّ عرضٍ
  /// **جديد** من استيراده. هذا الملفُّ في القائمة البيضاء سلفاً، فلا يتسرّب
  /// النوعُ لسلّة PicPos — الدالّةُ لا تُرجع إلا `SelectedModifier` ونصّاً.
  ///
  /// تُرجع null إن أُلغي الحوار، أو إن لم يكن للمنتج أيُّ مجموعةٍ وكان حقلُ
  /// الملاحظة مطفأً — فلا شيءَ يُعرض عندئذٍ.
  static Future<ModifierSelectionResult?> showForCartItem(
    BuildContext context,
    WidgetRef ref, {
    required int productId,
    required String productName,
    List<SelectedModifier> initialSelection = const [],
    String? initialNote,
    bool noteEnabled = true,
  }) async {
    List<ModifierGroupWithItems> groups;
    try {
      groups =
          await ref.read(productRepositoryProvider).getProductModifiers(productId);
    } catch (_) {
      groups = const [];
    }
    if (groups.isEmpty && !noteEnabled) return null;
    if (!context.mounted) return null;

    // الإجماليُّ الحيُّ فقط حين يكون السطرُ المقصودُ مؤكَّداً.
    final lines = ref
        .read(cartControllerProvider)
        .items
        .where((i) => i.productId == productId)
        .toList();
    final line = lines.length == 1 ? lines.single : null;

    return showDialog<ModifierSelectionResult>(
      context: context,
      barrierDismissible: false,
      builder: (c) => ModifierSelectionDialog(
        productName: productName,
        modifierGroups: groups,
        initialSelection: initialSelection,
        noteEnabled: noteEnabled,
        initialNote: initialNote,
        unitPrice: line == null
            ? null
            : NumberUtils.roundCurrency(line.effectivePrice -
                line.modifiers.fold<double>(0, (s, m) => s + m.extraPrice)),
        quantity: line?.quantity ?? 1,
      ),
    );
  }

  @override
  State<ModifierSelectionDialog> createState() => _ModifierSelectionDialogState();
}

class _ModifierSelectionDialogState extends State<ModifierSelectionDialog> {
  // groupId -> list of selected item IDs
  final Map<int, Set<int>> _selections = {};
  late double _quantity = widget.quantity;

  /// مجموعاتُ «إزالة مكونات»: نصٌّ للمطبخ بلا خصمِ سعر.
  static bool _isRemoval(ModifierGroupWithItems mg) =>
      mg.group.type == 'removal';

  // Separate groups into options (no-price items) and additions (with price)
  List<ModifierGroupWithItems> get _optionGroups => widget.modifierGroups
      .where((mg) => !_isRemoval(mg) && (mg.items.every((item) => item.extraPrice <= 0) || mg.group.type == 'option'))
      .toList();

  List<ModifierGroupWithItems> get _additionGroups => widget.modifierGroups
      .where((mg) => !_isRemoval(mg) && mg.items.any((item) => item.extraPrice > 0) && mg.group.type != 'option')
      .toList();

  List<ModifierGroupWithItems> get _removalGroups =>
      widget.modifierGroups.where(_isRemoval).toList();

  double _extraOf(ModifierGroupWithItems mg, double extraPrice) =>
      _isRemoval(mg) ? 0 : extraPrice;

  bool get _hasMandatory => widget.modifierGroups.any((mg) =>
      mg.items.isNotEmpty && (mg.group.isRequired || mg.group.minSelect > 0));

  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.initialNote ?? '');

    // استئنافُ اختياراتِ السطر إن وُجدت، وإلا فافتراضياتُ المجموعات.
    final resumed = widget.initialSelection.map((m) => m.itemId).toSet();
    for (final mg in widget.modifierGroups) {
      _selections[mg.group.id] = {};
      for (final item in mg.items) {
        final on = resumed.isEmpty ? item.isDefault : resumed.contains(item.id);
        if (on) {
          _selections[mg.group.id]!.add(item.id);
        }
      }
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  /// يغلّف المعدِّلات بالملاحظة. لما الحقلُ مطفأً تُمرَّر [initialNote] كما
  /// هي — فالحوارُ لم يعرضها ولا يجوز أن يمحوها.
  ModifierSelectionResult _result(List<SelectedModifier> modifiers) {
    if (!widget.noteEnabled) {
      return ModifierSelectionResult(
        modifiers: modifiers,
        note: widget.initialNote,
        quantity: widget.quantityAdjustable ? _quantity : null,
      );
    }
    final note = _noteController.text.trim();
    return ModifierSelectionResult(
      modifiers: modifiers,
      note: note.isEmpty ? null : note,
      quantity: widget.quantityAdjustable ? _quantity : null,
    );
  }

  double get _totalExtra {
    double total = 0;
    for (final mg in widget.modifierGroups) {
      final selected = _selections[mg.group.id] ?? {};
      for (final item in mg.items) {
        if (selected.contains(item.id)) {
          total += _extraOf(mg, item.extraPrice);
        }
      }
    }
    return total;
  }

  bool get _isValid {
    for (final mg in widget.modifierGroups) {
      final selected = _selections[mg.group.id] ?? {};
      // مجموعةٌ بلا عناصرَ فعّالةٍ لا يمكن استيفاؤها فلا تحبس البيع.
      if (mg.items.isEmpty) continue;
      if (mg.group.isRequired && selected.isEmpty) return false;
      if (selected.length < mg.group.minSelect) return false;
      if (mg.group.maxSelect > 0 && selected.length > mg.group.maxSelect) return false;
    }
    return true;
  }

  List<SelectedModifier> _buildResult() => [
        for (final mg in widget.modifierGroups)
          for (final m in modifiersOf(mg))
            if (_selections[mg.group.id]?.contains(m.itemId) ?? false) m,
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenSize = MediaQuery.of(context).size;
    final options = _optionGroups;
    final additions = _additionGroups;
    final removals = _removalGroups;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: screenSize.width * 0.08,
          vertical: screenSize.height * 0.06,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 700,
            maxHeight: screenSize.height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ─── Header ───
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primary,
                      AppColors.primary.withValues(alpha: 0.85),
                    ],
                  ),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(PhosphorIconsBold.forkKnife, color: Colors.white, size: IconScale.large),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.productName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FontScale.section,
                              fontWeight: FontWeight.w900,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr('اختر الخيارات والإضافات المطلوبة'),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: FontScale.caption,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(PhosphorIconsBold.x, color: Colors.white),
                    ),
                  ],
                ),
              ),

              // ─── Body: Scrollable Options & Additions ───
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Options section (no price)
                      if (options.isNotEmpty) ...[
                        _buildSectionHeader(
                          icon: PhosphorIconsBold.listChecks,
                          label: tr('الخيارات'),
                          color: theme.colorScheme.tertiary,
                          subtitle: tr('اختيارات بدون سعر إضافي'),
                        ),
                        const SizedBox(height: 12),
                        ...options.map((mg) => _buildGroupCard(mg, theme, isOption: true)),
                        const SizedBox(height: 24),
                      ],

                      // Additions section (with price)
                      if (additions.isNotEmpty) ...[
                        _buildSectionHeader(
                          icon: PhosphorIconsBold.plusCircle,
                          label: tr('الإضافات'),
                          color: AppColors.primary,
                          subtitle: tr('إضافات بسعر إضافي'),
                        ),
                        const SizedBox(height: 12),
                        ...additions.map((mg) => _buildGroupCard(mg, theme, isOption: false)),
                      ],

                      if (removals.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _buildSectionHeader(
                          icon: PhosphorIconsBold.minusCircle,
                          label: tr('إزالة مكونات'),
                          color: AppColors.warning,
                        ),
                        const SizedBox(height: 12),
                        ...removals.map((mg) => _buildGroupCard(mg, theme, isOption: true)),
                      ],
                    ],
                  ),
                ),
              ),

              // ─── Footer: Total + Actions ───
              ConfiguratorFooter(
                totalExtra: _totalExtra,
                unitPrice: widget.unitPrice,
                quantity: _quantity,
                onQuantity: widget.quantityAdjustable
                    ? (value) => setState(() => _quantity = value)
                    : null,
                noteField: widget.noteEnabled
                    ? buildItemNoteField(controller: _noteController)
                    : null,
                onCancel: () => Navigator.pop(context),
                onSkip: _hasMandatory
                    ? null
                    : () => Navigator.pop(context, _result(const [])),
                onConfirm: _isValid
                    ? () => Navigator.pop(context, _result(_buildResult()))
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// الحجم: مجموعةٌ إلزاميّةٌ باختيارٍ واحدٍ وفرقِ سعر، وسعرُ السطر معروف.
  bool _isSize(ModifierGroupWithItems mg) =>
      widget.unitPrice != null &&
      !_isRemoval(mg) &&
      mg.group.isRequired &&
      mg.group.maxSelect == 1 &&
      mg.items.any((item) => item.extraPrice > 0);

  /// الحجمُ يُعرض بسعره النهائيّ، وغيرُه بفرقه.
  String _chipPrice(ModifierGroupWithItems mg, double extraPrice) {
    final isSize = _isSize(mg);
    final value = isSize ? widget.unitPrice! + extraPrice : extraPrice;
    return '${isSize ? '' : '+'}${value.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}';
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String label,
    required Color color,
    String? subtitle,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: IconScale.medium, color: color),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: FontScale.title,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle,
                style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildGroupCard(ModifierGroupWithItems mg, ThemeData theme, {required bool isOption}) {
    final g = mg.group;
    final selected = _selections[g.id] ?? {};
    final isSingle = g.maxSelect == 1;
    final cardColor = isOption
        ? theme.colorScheme.tertiary.withValues(alpha: 0.04)
        : AppColors.primary.withValues(alpha: 0.04);
    final borderColor = isOption
        ? theme.colorScheme.tertiary.withValues(alpha: 0.15)
        : AppColors.primary.withValues(alpha: 0.15);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Group header
          Row(
            children: [
              Text(
                g.name,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (g.isRequired) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child:  Text(
                    tr('مطلوب *'),
                    style: const TextStyle(fontSize: FontScale.micro, color: AppColors.error, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
              const Spacer(),
              Text(
                isSingle
                    ? tr('اختر واحد')
                    : tr('اختر {p0}-{p1}', {'p0': g.minSelect, 'p1': g.maxSelect > 0 ? g.maxSelect : '∞'}),
                style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Items as chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: mg.items.map((item) {
              final isSelected = selected.contains(item.id);
              final chipColor = isOption
                  ? theme.colorScheme.tertiary
                  : AppColors.primary;

              return Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    setState(() {
                      if (isSingle) {
                        _selections[g.id] = isSelected ? {} : {item.id};
                      } else {
                        if (isSelected) {
                          _selections[g.id]!.remove(item.id);
                        } else {
                          if (g.maxSelect == 0 || selected.length < g.maxSelect) {
                            _selections[g.id]!.add(item.id);
                          }
                        }
                      }
                    });
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? chipColor.withValues(alpha: 0.15)
                          : theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? chipColor.withValues(alpha: 0.6)
                            : context.picposHairline,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSelected
                              ? PhosphorIconsBold.checkCircle
                              : PhosphorIconsBold.circle,
                          size: IconScale.action,
                          color: isSelected ? chipColor : context.picposMuted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.name,
                          style: TextStyle(
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            color: isSelected ? chipColor : null,
                          ),
                        ),
                        if (_isSize(mg) ||
                            (item.extraPrice > 0 && !_isRemoval(mg))) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _chipPrice(mg, item.extraPrice),
                              style: const TextStyle(
                                fontSize: FontScale.micro,
                                color: AppColors.success,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
