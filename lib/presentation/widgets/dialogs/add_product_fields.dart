part of 'add_product_dialog.dart';

mixin _AddProductFields on ConsumerState<AddProductDialog> {
  // ISS-13: Delegated to ProductFormHelpers
  Widget _buildSectionHeader(String title, IconData icon, Color color) =>
      ProductFormHelpers.buildSectionHeader(title, icon, color);

  // ISS-13: Delegated to ProductFormHelpers
  Widget _buildPriceField(TextEditingController controller, String label,
          {IconData? icon, String? errorText}) =>
      _buildCompactTextField(controller, label,
          icon: icon, isNumber: true, nonNegativePrice: true, errorText: errorText);

  Widget _buildCompactTextField(
    TextEditingController controller,
    String label, {
    IconData? icon,
    bool isNumber = false,
    bool nonNegativePrice = false,
    String? errorText,
  }) =>
      ProductFormHelpers.buildCompactTextField(controller, label,
          icon: icon,
          isNumber: isNumber,
          nonNegativePrice: nonNegativePrice,
          errorText: errorText,
          onChanged: (_) => setState(() {}));

  // ISS-13: Delegated to ProductFormHelpers
  Widget _buildMiniTextField(
      TextEditingController controller, String label,
      {bool nonNegativePrice = false}) =>
      ProductFormHelpers.buildMiniTextField(controller, label,
          nonNegativePrice: nonNegativePrice,
          onChanged: (_) => setState(() {}));
}
