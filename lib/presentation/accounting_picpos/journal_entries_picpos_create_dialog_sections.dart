part of 'journal_entries_picpos_screen.dart';

extension _JournalEntriesPicposCreateDialogSectionsX on _JournalEntriesPicPosScreenState {
  void showTemplateSelectionDialog(BuildContext context, IAccountingRepository repo) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PicPosDialog(
        icon: PhosphorIconsBold.copy,
        title: tr('اختيار قالب قيد'),
        subtitle: tr('ابدأ القيدَ من قالبٍ نشطٍ بدل إدخاله من الصفر'),
        width: 520,
        // ⚠️ الجسمُ قائمةٌ متمرّرةٌ بارتفاعٍ ثابت. فلو بقي `scrollable` على
        //    افتراضه لصارت تمريرتان متداخلتان في المحور نفسِه — والقائمةُ
        //    محدودةٌ هنا بـ`SizedBox` فلا تنهار، لكنّ التمريرَ يصير مربكاً.
        scrollable: false,
        onCancel: () => Navigator.pop(ctx),
        body: [
          SizedBox(
            height: 300,
            child: StreamBuilder<List<JournalEntryTemplateData>>(
              stream: repo.watchActiveTemplates(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final templates = snapshot.data!;
                if (templates.isEmpty) {
                  return Center(
                    child: Text(tr('لا توجد قوالب نشطة مسجلة.'), style: GoogleFonts.cairo(color: context.picposMuted)),
                  );
                }
                return ListView.separated(
                  itemCount: templates.length,
                  separatorBuilder: (context, index) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final t = templates[index];
                    return ListTile(
                      leading: const Icon(PhosphorIconsBold.notebook, color: AppColors.primary),
                      title: Text(t.name, style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                      subtitle: t.description?.isNotEmpty == true ? Text(t.description!, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(fontSize: FontScale.caption)) : null,
                      onTap: () async {
                        Navigator.pop(ctx);
                        final lines = await repo.getTemplateLinesWithAccounts(t.id);
                        if (!context.mounted) return;
                        showCreateEntryDialog(context, initialTemplate: t, templateLines: lines);
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
