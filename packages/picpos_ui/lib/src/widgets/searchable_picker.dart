import 'package:flutter/material.dart';

/// One searchable selection surface for long warehouse, party and safe lists.
class SearchablePicker<T extends Object> extends StatelessWidget {
  const SearchablePicker({super.key, required this.label, required this.searchHint,
    required this.emptyText, required this.options, required this.labelOf,
    required this.searchTextOf, required this.normalize, required this.onChanged,
    this.value});
  final String label, searchHint, emptyText;
  final List<T> options;
  final T? value;
  final String Function(T) labelOf, searchTextOf;
  final String Function(String) normalize;
  final ValueChanged<T>? onChanged;

  Future<void> _choose(BuildContext context) async {
    final selected = await showDialog<T>(context: context,
      builder: (_) => _PickerDialog<T>(picker: this));
    if (selected != null) onChanged?.call(selected);
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onChanged == null ? null : () => _choose(context),
    child: Padding(padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [Expanded(child: Text(value == null ? label :
        '$label: ${labelOf(value!)}', softWrap: true)),
        const Icon(Icons.search)])));
}

class _PickerDialog<T extends Object> extends StatefulWidget {
  const _PickerDialog({required this.picker});
  final SearchablePicker<T> picker;
  @override
  State<_PickerDialog<T>> createState() => _PickerDialogState<T>();
}

class _PickerDialogState<T extends Object> extends State<_PickerDialog<T>> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final picker = widget.picker;
    final tokens = picker.normalize(_query).split(' ').where((s) => s.isNotEmpty);
    final filtered = picker.options.where((option) {
      final text = picker.normalize(picker.searchTextOf(option));
      return tokens.every(text.contains);
    }).toList();
    return AlertDialog(title: Text(picker.label), content: SizedBox(
      width: 440, height: MediaQuery.sizeOf(context).height * .55,
      child: Column(children: [TextField(autofocus: true,
        decoration: InputDecoration(labelText: picker.searchHint, prefixIcon: const Icon(Icons.search)),
        onChanged: (query) => setState(() => _query = query)),
        Expanded(child: filtered.isEmpty ? Center(child: Text(picker.emptyText)) :
          ListView.builder(itemCount: filtered.length, itemBuilder: (context, index) =>
            ListTile(title: Text(picker.labelOf(filtered[index])),
              onTap: () => Navigator.pop(context, filtered[index])))),
      ])));
  }
}
