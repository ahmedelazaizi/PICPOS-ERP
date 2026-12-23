part of 'delivery_management_screen.dart';

extension _DeliveryManagementScreenSectionsX on _DeliveryManagementBodyState {
  Widget _buildEmptyState(String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(PhosphorIconsLight.info, size: IconScale.illustrationLarge, color: Colors.grey[400]),
          const SizedBox(height: 16),
          Text(
            message,
            style: TextStyle(color: Colors.grey[600], fontSize: FontScale.title),
          ),
        ],
      ),
    );
  }
}
