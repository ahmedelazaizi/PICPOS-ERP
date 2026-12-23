part of 'journal_entries_screen.dart';

extension _JournalEntriesScreenSectionsX on _JournalEntriesScreenState {
  Widget _buildHeader(BuildContext context, IAccountingRepository accountingRepo) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primaryDark, AppColors.primary],
          begin: AlignmentDirectional.topEnd,
          end: AlignmentDirectional.bottomStart,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryDark.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(PhosphorIconsBold.notebook, color: Colors.white, size: IconScale.large),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('دفتر اليومية'),
                style: GoogleFonts.cairo(fontSize: FontScale.metric, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              Text(
                tr('جميع القيود المحاسبية (التلقائية واليدوية)'),
                style: GoogleFonts.cairo(fontSize: FontScale.micro, color: Colors.white.withValues(alpha: 0.7)),
              ),
            ],
          ),
          const Spacer(),
          // Bulk print/export
          OutlinedButton.icon(
            onPressed: () => _printAllEntries(accountingRepo),
            icon: const Icon(PhosphorIconsBold.printer, size: IconScale.small),
            label: Text(tr('طباعة/PDF'), style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(width: 8),
          // Excel export
          OutlinedButton.icon(
            onPressed: () => _exportAllEntriesToExcel(accountingRepo),
            icon: const Icon(PhosphorIconsBold.fileXls, size: IconScale.small),
            label: Text(tr('تصدير Excel'), style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const JournalTemplatesScreen())),
            icon: const Icon(PhosphorIconsBold.notebook, size: IconScale.small),
            label: Text(tr('قوالب القيود'), style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: () => showTemplateSelectionDialog(context, accountingRepo),
            icon: const Icon(PhosphorIconsBold.copy, size: IconScale.action),
            label: Text(tr('من قالب'), style: GoogleFonts.cairo(fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.9),
              foregroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: () => showCreateEntryDialog(context),
            icon: const Icon(PhosphorIconsBold.plus, size: IconScale.action),
            label: Text(tr('قيد يدوي'), style: GoogleFonts.cairo(fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }
}
