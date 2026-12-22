import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import '../../../picpos_shell/picpos_surface.dart';

/// Discount dialog with percentage and value tabs
class CartDiscountDialog extends StatefulWidget {
  final double subtotal;
  final double currentDiscountPercent;
  final double? maxDiscountPercent;
  final Function(double percent) onApply;

  /// اختياري (بند ٦ — ب): إن مُرِّر، ففي تبويب «قيمة» يُمرَّر المبلغُ **كما
  /// أُدخل** إليه بدل تحويله إلى نسبة، ولا يُستدعى [onApply] حينها. الشاشةُ
  /// القديمة لا تمرّره فيبقى سلوكُها (قيمة → نسبة) كما هو.
  final Function(double amount)? onApplyAmount;
  final VoidCallback onRemove;

  const CartDiscountDialog({
    super.key,
    required this.subtotal,
    required this.currentDiscountPercent,
    this.maxDiscountPercent,
    required this.onApply,
    this.onApplyAmount,
    required this.onRemove,
  });

  @override
  State<CartDiscountDialog> createState() => _CartDiscountDialogState();
}

class _CartDiscountDialogState extends State<CartDiscountDialog> {
  bool _isPercentMode = true;
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.currentDiscountPercent > 0
          ? widget.currentDiscountPercent.toString()
          : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title:  Text(tr('الخصم')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Toggle tabs
            Container(
              decoration: BoxDecoration(
                color: context.picposField,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(child: _buildTab(tr('نسبة %'), true)),
                  Expanded(
                    child: _buildTab(
                      tr('قيمة {p0}', {'p0': AppConstants.currencySymbolEn}),
                      false,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Max discount warning
            if (widget.maxDiscountPercent != null)
              Container(
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.orange.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      color: Colors.orange,
                      size: IconScale.action,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      tr('الحد الأقصى: {p0}%', {'p0': widget.maxDiscountPercent!.toStringAsFixed(0)}),
                      style: const TextStyle(
                        color: Colors.orange,
                        fontWeight: FontWeight.bold,
                        fontSize: FontScale.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),

            // Input field
            TextField(
              controller: _controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: _isPercentMode ? tr('نسبة الخصم') : tr('قيمة الخصم'),
                suffixText: _isPercentMode
                    ? '%'
                    : AppConstants.currencySymbolEn,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                errorText: _getValidationError(),
              ),
              onChanged: (_) => setState(() {}),
            ),

            // Preview
            if (_controller.text.isNotEmpty && widget.subtotal > 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                     Text(
                      tr('قيمة الخصم:'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${_calculateDiscountAmount().toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.success,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),

            // Quick buttons
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _isPercentMode
                  ? [5, 10, 15, 20, 25]
                        .map((v) => _buildQuickButton('$v%', v.toDouble()))
                        .toList()
                  : [10, 20, 50, 100]
                        .map(
                          (v) => _buildQuickButton(
                            '$v ${AppConstants.currencySymbolEn}',
                            v.toDouble(),
                          ),
                        )
                        .toList(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: widget.onRemove,
            child:  Text(tr('إزالة الخصم')),
          ),
          ElevatedButton(onPressed: _apply, child:  Text(tr('تطبيق'))),
        ],
      ),
    );
  }

  Widget _buildTab(String label, bool isPercent) {
    final isSelected = _isPercentMode == isPercent;
    return GestureDetector(
      onTap: () {
        setState(() {
          _isPercentMode = isPercent;
          _controller.clear();
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: isSelected ? Colors.white : context.picposText,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildQuickButton(String label, double value) {
    return ActionChip(
      label: Text(label),
      onPressed: () {
        _controller.text = value.toString();
        setState(() {});
      },
    );
  }

  double _calculateDiscountAmount() {
    final inputValue = double.tryParse(_controller.text) ?? 0;
    if (_isPercentMode) {
      return widget.subtotal * (inputValue / 100);
    } else {
      return inputValue;
    }
  }

  String? _getValidationError() {
    if (widget.maxDiscountPercent == null) return null;
    final inputValue = double.tryParse(_controller.text) ?? 0;
    if (inputValue <= 0) return null;

    double percent;
    if (_isPercentMode) {
      percent = inputValue;
    } else {
      percent = widget.subtotal > 0 ? (inputValue / widget.subtotal * 100) : 0;
    }

    if (percent > widget.maxDiscountPercent!) {
      return tr('تجاوز الحد الأقصى ({p0}%)', {'p0': widget.maxDiscountPercent!.toStringAsFixed(0)});
    }
    return null;
  }

  void _apply() {
    final inputValue = double.tryParse(_controller.text) ?? 0;
    double percent;

    if (!_isPercentMode && widget.onApplyAmount != null) {
      widget.onApplyAmount!(inputValue < 0 ? 0 : inputValue);
      if (context.mounted) Navigator.pop(context);
      return;
    }

    if (_isPercentMode) {
      percent = inputValue.clamp(0, 100);
    } else {
      // Convert value to percentage
      if (widget.subtotal > 0) {
        percent = (inputValue / widget.subtotal * 100).clamp(0, 100);
      } else {
        percent = 0;
      }
    }

    // Enforce max discount limit
    final maxPercent = widget.maxDiscountPercent;
    if (maxPercent != null && percent > maxPercent) {
      percent = maxPercent;
    }

    widget.onApply(percent);
    if (context.mounted) Navigator.pop(context);
  }
}
