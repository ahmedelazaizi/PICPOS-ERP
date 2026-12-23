part of 'fixed_assets_screen.dart';

/// Feature 052: small read-only "label : value" row used by the asset edit
/// dialog to display immutable acquisition data (code, category, purchase
/// price/date, useful life, depreciation method, linked GL account). Kept
/// tight (≤ ~26px tall) so the edit form doesn't grow into a wall of text.
class _ImmutableFieldRow extends StatelessWidget {
  final String label;
  final String value;
  const _ImmutableFieldRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(
              '$label:',
              style: const TextStyle(
                  fontSize: FontScale.caption, color: Colors.grey, fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: FontScale.caption),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
