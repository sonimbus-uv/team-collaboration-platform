import 'package:flutter/foundation.dart';

import '../../data/auth/auth-repository.dart';

import '../../data/auth/auth-api-client.dart';
import '../../utilities/passwordValidation.dart';

enum PasswordChangeResult { changed, signInRequired, failed }

class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel(this._repository);

  final AuthRepository _repository;
  bool _disposed = false;
  bool isLoggingOut = false;
  String? logoutError;

  bool changingPassword = false;
  String? passwordError;

  Future<PasswordChangeResult> changePassword(
    String current,
    String replacement,
    String confirmation,
  ) async {
    if (changingPassword || isLoggingOut) return PasswordChangeResult.failed;
    if (current.isEmpty || replacement.isEmpty || confirmation.isEmpty) {
      passwordError = 'Completa los tres campos.';
    } else if (replacement != confirmation) {
      passwordError = 'Las contraseñas no coinciden.';
    } else if (current == replacement) {
      passwordError = 'Elige una contraseña diferente de la actual.';
    } else if (!isValidAuthPassword(replacement)) {
      passwordError =
          'La nueva contraseña debe cumplir los requisitos indicados.';
    } else {
      passwordError = null;
      changingPassword = true;
      notifyListeners();
      try {
        await _repository.changePassword(current, replacement);
        return PasswordChangeResult.changed;
      } on LoginException catch (e) {
        if (e.statusCode == 401) return PasswordChangeResult.signInRequired;
        passwordError = switch (e.problem) {
          '/problems/invalid-current-password' =>
            'La contraseña actual es incorrecta.',
          '/problems/invalid-password' =>
            'Revisa los requisitos de la nueva contraseña.',
          '/problems/password-unchanged' =>
            'Elige una contraseña diferente de la actual.',
          '/problems/password-change-not-allowed' =>
            'Esta cuenta no permite cambiar la contraseña.',
          '/problems/credentials-changed' =>
            'Las credenciales cambiaron. Vuelve a iniciar sesión.',
          _ when e.statusCode == 429 =>
            'Demasiados intentos. Inténtalo más tarde.',
          _ => 'No se pudo confirmar el cambio. Comprueba tu conexión e inténtalo de nuevo.',
        };
      } on Exception {
        passwordError = 'No se pudo completar el cambio de contraseña.';
      } finally {
        changingPassword = false;
        if (!_disposed) notifyListeners();
      }
      return PasswordChangeResult.failed;
    }
    notifyListeners();
    return PasswordChangeResult.failed;
  }

  void clearLogoutError() {
    if (logoutError == null) return;
    logoutError = null;
    notifyListeners();
  }

  Future<bool> logout() async {
    if (isLoggingOut || changingPassword) return false;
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
