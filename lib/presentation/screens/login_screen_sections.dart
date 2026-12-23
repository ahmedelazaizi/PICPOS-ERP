part of 'login_screen.dart';

extension _LoginScreenSectionsX on _LoginScreenState {
  Widget _socialDot({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          child: Icon(icon, size: IconScale.action, color: color),
        ),
      ),
    );
  }
}
