import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/widgets/app_toast.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/repositories/accounting_repository.dart';
import '../../../services/network_service.dart';
import 'coa_shared.dart';
import '../../picpos_shell/picpos_surface.dart';

// ═══════════════════════════════════════════════════════════════════════════
// COA DIALOGS — Delete, Ledger
// ═══════════════════════════════════════════════════════════════════════════

/// Shows the Delete confirmation dialog.
void confirmDeleteAccount(
  BuildContext context,
  IAccountingRepository repo,
  Account account,
) {
  showDialog(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title:  Text(tr('تأكيد الحذف')),
        content: Text(tr('هل أنت متأكد من حذف حساب "{p0}"؟\n\nسيتم حذف جميع الحسابات الفرعية التابعة.', {'p0': account.name})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:  Text(tr('إلغاء')),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                await repo.deleteAccount(account.id);
                if (ctx.mounted) Navigator.pop(ctx);
                // Notify connected clients
                NetworkService.instance.broadcastChange('accounts');
                if (context.mounted) {
                  AppToast.show(context, tr('تم حذف الحساب'), type: ToastType.warning);
                }
              } catch (e) {
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  AppToast.show(context, tr('خطأ: {p0}', {'p0': e.toString()}), type: ToastType.error);
                }
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child:  Text(tr('حذف')),
          ),
        ],
      ),
    ),
  );
}

/// Shows the Account Ledger dialog.
void showAccountLedger(
  BuildContext context,
  IAccountingRepository repo,
  Account account,
) {
  final now = DateTime.now();
  var fromDate = DateTime(now.year, now.month, 1);
  var toDate = now;

  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          child: Container(
            width: 700,
            constraints: const BoxConstraints(maxHeight: 550),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(PhosphorIconsBold.book, color: AppColors.primary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('دفتر أستاذ: {p0} - {p1}', {'p0': account.code, 'p1': account.name}),
                        style: GoogleFonts.cairo(fontSize: FontScale.title, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(PhosphorIconsBold.x, size: IconScale.action),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const Divider(),
                Row(
                  children: [
                    Icon(PhosphorIconsBold.calendarBlank, size: IconScale.action, color: context.picposMuted),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () async {
                        final picked = await showDateRangePicker(
                          context: ctx,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                          initialDateRange: DateTimeRange(start: fromDate, end: toDate),
                          locale: const Locale('ar'),
                        );
                        if (picked != null) {
                          setDialogState(() {
                            fromDate = picked.start;
                            toDate = picked.end;
                          });
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          border: Border.all(color: context.picposHairline),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${fromDate.day}/${fromDate.month}/${fromDate.year} — ${toDate.day}/${toDate.month}/${toDate.year}',
                          style: GoogleFonts.cairo(fontSize: FontScale.bodySmall, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    const Spacer(),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    key: ValueKey('ledger_${fromDate}_$toDate'),
                    future: repo.getAccountLedger(account.id, fromDate, toDate),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final ledger = snapshot.data!;
                      if (ledger.length <= 1) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(PhosphorIconsBold.bookOpen, size: IconScale.illustration, color: context.picposMuted),
                              const SizedBox(height: 8),
                              Text(tr('لا توجد حركات في هذه الفترة'),
                                  style: GoogleFonts.cairo(color: context.picposMuted)),
                            ],
                          ),
                        );
                      }
                      return SingleChildScrollView(
                        child: Table(
                          columnWidths: const {
                            0: FixedColumnWidth(90),
                            1: FlexColumnWidth(),
                            2: FixedColumnWidth(80),
                            3: FixedColumnWidth(80),
                            4: FixedColumnWidth(90),
                          },
                          border: TableBorder.all(color: context.picposHairline, width: 0.5),
                          children: [
                            TableRow(
                              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.06)),
                              children: [
                                _ledgerCell(context, tr('التاريخ'), isHeader: true),
                                _ledgerCell(context, tr('البيان'), isHeader: true),
                                _ledgerCell(context, tr('مدين'), isHeader: true),
                                _ledgerCell(context, tr('دائن'), isHeader: true),
                                _ledgerCell(context, tr('الرصيد'), isHeader: true),
                              ],
                            ),
                            ...ledger.map((row) {
                              final date = row['entry_date'] as DateTime;
                              final isOpening = row['is_opening'] == true;
                              return TableRow(
                                decoration: isOpening
                                    ? BoxDecoration(color: AppColors.info.withValues(alpha: 0.05))
                                    : null,
                                children: [
                                  _ledgerCell(context, isOpening ? '' : '${date.day}/${date.month}'),
                                  _ledgerCell(context, 
                                    isOpening ? tr('رصيد أول المدة') : '${row['description'] ?? ''}',
                                  ),
                                  _ledgerCell(context, 
                                    isOpening ? '' : formatAccountAmount(row['debit'] as double),
                                  ),
                                  _ledgerCell(context, 
                                    isOpening ? '' : formatAccountAmount(row['credit'] as double),
                                  ),
                                  _ledgerCell(context, 
                                    formatAccountAmount(row['balance'] as double),
                                    isBold: true,
                                  ),
                                ],
                              );
                            }),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _ledgerCell(BuildContext context, String text, {bool isHeader = false, bool isBold = false}) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: Text(
      text,
      style: GoogleFonts.cairo(
        fontSize: isHeader ? 11 : 12,
        fontWeight: isHeader || isBold ? FontWeight.w700 : FontWeight.normal,
        color: isHeader ? AppColors.primary : context.picposText,
      ),
      textAlign: TextAlign.center,
    ),
  );
}
