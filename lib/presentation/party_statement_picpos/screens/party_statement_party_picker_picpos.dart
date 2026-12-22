part of 'party_statement_picpos_screen.dart';

/// منتقي الطرف — بحثٌ بالاسم والكود والهاتف على القائمة المحصورة بالفروع.
///
/// [initialQuery] ≠ null ⇒ فتحه المساعدُ بنصِّ الطرف المملوء: يُوضَع في الحقل،
/// وتُطبَّع المطابقةُ (ألف/ياء/تاء مربوطة/تشكيل) طوالَ عمر هذا الحوار. وبلاه
/// (فتحُ المستخدم) يبقى البحثُ كما كان حرفاً بحرف.
class _PartyPickerDialog extends StatefulWidget {
  const _PartyPickerDialog({
    required this.parties,
    required this.selectedId,
    required this.isSupplier,
    this.initialQuery,
  });

  final List<Party> parties;
  final int? selectedId;
  final bool isSupplier;
  final String? initialQuery;

  @override
  State<_PartyPickerDialog> createState() => _PartyPickerDialogState();
}

class _PartyPickerDialogState extends State<_PartyPickerDialog> {
  late String _q = widget.initialQuery ?? '';
  late final TextEditingController? _ctl = widget.initialQuery == null
      ? null
      : TextEditingController(text: widget.initialQuery);

  @override
  void dispose() {
    _ctl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final fromAssistant = widget.initialQuery != null;
    final rows = q.isEmpty
        ? widget.parties
        : widget.parties.where((p) {
            if (fromAssistant) {
              return assistantPartyMatches(
                name: p.name,
                code: p.code,
                phone: p.phone,
                query: _q,
              );
            }
            return p.name.toLowerCase().contains(q) ||
                (p.code ?? '').toLowerCase().contains(q) ||
                (p.phone ?? '').contains(q);
          }).toList();
    final label = widget.isSupplier ? tr('مورد') : tr('عميل');

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: context.picposCard,
        title: Text(
          tr('اختر {label}', {'label': label}),
          style: TextStyle(
            fontSize: FontScale.bodyLarge,
            fontWeight: FontWeight.w800,
            color: context.picposText,
          ),
        ),
        content: SizedBox(
          width: 420,
          height: 440,
          child: Column(
            children: [
              TextField(
                key: const Key('party_picker_search'),
                controller: _ctl,
                autofocus: true,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  hintText: tr('ابحث بالاسم أو الكود أو الهاتف…'),
                  prefixIcon: const Icon(
                    PhosphorIconsBold.magnifyingGlass,
                    size: IconScale.action,
                  ),
                  filled: true,
                  fillColor: context.picposField,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: BorderSide(color: context.picposHairline),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: rows.isEmpty
                    ? Center(
                        child: Text(
                          tr('لا {label} يطابق البحث', {'label': label}),
                          style: TextStyle(
                            fontSize: FontScale.compat125,
                            fontWeight: FontWeight.w700,
                            color: context.picposMuted,
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final p = rows[i];
                          final on = p.id == widget.selectedId;
                          return ListTile(
                            key: Key('party_picker_row_${p.id}'),
                            dense: true,
                            selected: on,
                            leading: Icon(
                              widget.isSupplier
                                  ? PhosphorIconsBold.truck
                                  : PhosphorIconsBold.storefront,
                              size: IconScale.action,
                              color: on
                                  ? AppColors.primary
                                  : context.picposMuted,
                            ),
                            title: Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FontScale.bodySmall,
                                fontWeight: FontWeight.w700,
                                color: context.picposText,
                              ),
                            ),
                            subtitle: Text(
                              [
                                if ((p.code ?? '').isNotEmpty) p.code!,
                                if ((p.phone ?? '').isNotEmpty) p.phone!,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FontScale.micro,
                                fontWeight: FontWeight.w600,
                                color: context.picposMuted,
                              ),
                            ),
                            onTap: () => Navigator.pop(context, p),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إلغاء')),
          ),
        ],
      ),
    );
  }
}
