import 'package:flutter/foundation.dart';

import '../../data/auth/auth-repository.dart';

class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel(this._repository);

  final AuthRepository _repository;
  bool _disposed = false;
  bool isLoggingOut = false;
  String? logoutError;

  void clearLogoutError() {
    if (logoutError == null) return;
    logoutError = null;
    notifyListeners();
  }

  Future<bool> logout() async {
    if (isLoggingOut) return false;
    isLoggingOut = true;
    logoutError = null;
    notifyListeners();
    try {
      await _repository.logout();
      return true;
    } on Exception {
      logoutError = 'No se pudo cerrar la sesión. Inténtalo de nuevo.';
      return false;
    } finally {
      isLoggingOut = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
