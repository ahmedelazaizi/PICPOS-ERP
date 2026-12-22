import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/config/brand.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../../core/fiscal_activation/fy_pending.dart';
import '../../data/providers/fiscal_year_pending_provider.dart';
import '../../data/providers/providers.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
import 'fiscal_year_activation_dialog.dart';

/// Shows a blocking dialog when no fiscal year covers the current date.
/// There is no password here: the user either skips, enters the activation
/// code from Avalon (the year is created right in the activation dialog), or
/// goes to the fiscal year management screen.
class FiscalYearGateDialog {
  FiscalYearGateDialog._();

  // Vendor contact info — from `Brand`, not hard-coded. A brand that
  // declares none hides the block entirely (see `Brand.vendorName`).
  static const String _developerCompany = Brand.vendorName;
  static const String _developerPhone = Brand.vendorPhone;
  static const String _developerEmail = Brand.vendorEmail;
  static const String _developerWebsite = Brand.vendorWebsite;

  /// Checks whether a valid fiscal year exists for today.
  /// If not, shows a blocking dialog.
  /// Call this from the main screen's initState/postFrameCallback.
  /// Returns true if the user chose to go to the fiscal year screen.
  /// Returns false if no issue was found, the user skipped, or a year was
  /// created from the activation code.
  static Future<bool> check(BuildContext context, WidgetRef ref) async {
    try {
      final db = ref.read(databaseProvider);
      final currentFy = await db.getCurrentFiscalYear();
      final now = DateTime.now();

      String? message;

      if (currentFy == null) {
        // No fiscal year at all
        message =
            tr('لا توجد سنة مالية مفتوحة حالياً.\nيجب فتح سنة مالية جديدة لتتمكن من تسجيل العمليات.');
      } else if (currentFy.endDate.isBefore(now)) {
        // Fiscal year has expired
        message =
            tr('انتهت السنة المالية "{p0}" بتاريخ {p1}.\nيرجى التواصل مع الشركة المصممة لفتح سنة مالية جديدة.', {'p0': currentFy.name, 'p1': _formatDate(currentFy.endDate)});
      } else if (currentFy.isClosed) {
        // Fiscal year is closed
        message =
            tr('السنة المالية "{p0}" مغلقة.\nيرجى فتح سنة مالية جديدة لتتمكن من تسجيل العمليات.', {'p0': currentFy.name});
      }

      if (message == null) {
        // All good. FYA-D / d7: a year the program opened by itself waits for an
        // activation code; say so (a notice, never a block of selling).
        if (context.mounted) await _noticePending(context, ref);
        return false;
      }

      if (!context.mounted) return false;

      final result = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _FiscalYearGateContent(message: message!),
      );
      return result == true;
    } catch (e) {
      // Don't block app launch on error — just log it
      debugPrint('[FiscalYearGate] Error checking fiscal year: $e');
      return false;
    }
  }

  static Future<void> _noticePending(BuildContext context, WidgetRef ref) async {
    final notices = [...await ref.read(fiscalYearPendingNoticesProvider.future)];
    if (notices.isEmpty || !context.mounted) return;
    notices.sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
    await showDialog<void>(
      context: context,
      builder: (ctx) => _PendingYearNotice(notice: notices.first),
    );
  }

  static String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}

/// FYA-D / d7: the year the program opened by itself is waiting for a code.
class _PendingYearNotice extends StatelessWidget {
  const _PendingYearNotice({required this.notice});

  final FyPendingNotice notice;

  @override
  Widget build(BuildContext context) {
    final color = notice.blocked ? AppColors.error : AppColors.warning;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        key: const Key('fy_pending_notice'),
        title: Row(
          children: [
            Icon(PhosphorIconsBold.hourglassMedium, color: color, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('سنة مالية بانتظار التفعيل'),
                style: GoogleFonts.cairo(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Text(
            notice.message,
            key: const Key('fy_pending_notice_text'),
            style: GoogleFonts.cairo(fontSize: FontScale.bodySmall),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('fy_pending_notice_later'),
            onPressed: () => Navigator.pop(context),
            child: Text(tr('لاحقاً')),
          ),
          ElevatedButton.icon(
            key: const Key('fy_pending_notice_activate'),
            onPressed: () async {
              final done = await FiscalYearActivationDialog.show(
                context,
                activateExisting: true,
              );
              if (done && context.mounted) Navigator.pop(context);
            },
            icon: const Icon(PhosphorIconsBold.seal, size: IconScale.small),
            label: Text(tr('تفعيل السنة المعلَّقة'), style: GoogleFonts.cairo()),
          ),
        ],
      ),
    );
  }
}

class _FiscalYearGateContent extends StatelessWidget {
  final String message;

  const _FiscalYearGateContent({required this.message});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(
              PhosphorIconsBold.calendarX,
              color: AppColors.error,
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('تنبيه السنة المالية'),
                style: GoogleFonts.cairo(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Warning message
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      PhosphorIconsBold.warning,
                      color: AppColors.error,
                      size: IconScale.medium,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        message,
                        style: GoogleFonts.cairo(
                          fontSize: FontScale.bodySmall,
                          color: AppColors.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Vendor block — omitted entirely for brands with no vendor info.
              if (Brand.hasVendorInfo) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('بيانات الشركة المصممة:'),
                      style: GoogleFonts.cairo(
                        fontSize: FontScale.caption,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _infoRow(context, PhosphorIconsBold.buildings,
                        FiscalYearGateDialog._developerCompany),
                    _infoRow(context, PhosphorIconsBold.phone,
                        FiscalYearGateDialog._developerPhone),
                    _infoRow(context, PhosphorIconsBold.envelope,
                        FiscalYearGateDialog._developerEmail),
                    _infoRow(context, PhosphorIconsBold.globe,
                        FiscalYearGateDialog._developerWebsite),
                  ],
                ),
              ),
              ],

              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),

              Text(
                tr('لفتح سنة مالية جديدة أدخل رمز التفعيل الذي تصدره Avalon، أو انتقل إلى شاشة السنوات المالية.'),
                style: GoogleFonts.cairo(
                    fontSize: FontScale.caption, color: context.picposSecondary),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('تخطي')),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              // The year is created inside the activation dialog; there is
              // nothing left to navigate to, so the gate closes with false.
              final created = await FiscalYearActivationDialog.show(
                context,
                createDirectly: true,
              );
              if (created && context.mounted) Navigator.pop(context, false);
            },
            icon: const Icon(PhosphorIconsBold.seal, size: IconScale.small),
            label: Text(tr('إدخال رمز التفعيل'), style: GoogleFonts.cairo()),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(PhosphorIconsBold.calendarBlank, size: IconScale.small),
            label: Text(tr('الانتقال إلى السنوات المالية'),
                style: GoogleFonts.cairo()),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(BuildContext context, IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: IconScale.compact, color: context.picposSecondary),
          const SizedBox(width: 6),
          Text(
            text,
            style: GoogleFonts.cairo(
                fontSize: FontScale.caption, color: context.picposSecondary),
          ),
        ],
      ),
    );
  }
}
