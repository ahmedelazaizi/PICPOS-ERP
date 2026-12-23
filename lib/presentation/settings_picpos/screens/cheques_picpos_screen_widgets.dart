part of 'cheques_picpos_screen.dart';

/// الحالتان اللتان تعنيان «عند البنك تحت التحصيل».
///
/// ⚠️ اقرأها في كلّ ترشيحٍ بدل `== 'deposited'` — راجع [_statusLabels].
bool _isDeposited(String s) =>
    s == 'deposited' || s == 'deposited_for_collection';
