import '../../utilities/app_errors.dart';
import '../../data/auth/authApiClient.dart';

import '../../data/auth/authRepository.dart';
import '../../data/auth/googleSignIn.dart';
import '../../data/auth/registrationAttempt.dart';
import '../../utilities/emailValidation.dart';
import '../../utilities/passwordValidation.dart';
import 'registrationActionViewModel.dart';

class RegisterViewModel extends RegistrationActionViewModel {
  RegisterViewModel(this._repo);
  final AuthRepository _repo;

  Future<bool> loginWithGoogle() async =>
      await run(() async {
        try {
          await _repo.loginWithGoogle();
          return true;
        } on GoogleSignInException catch (e, stack) {
          AppErrors.record('auth.google', e, stack);
          error = googleSignInError(e);
          return false;
        } on LoginException catch (e) {
          error = googleSignInError(e);
          return false;
        }
      }, '') ??
      false;

  Future<RegistrationAttempt?> register(
    String email,
    String password,
    String confirmation,
  ) async {
    if (busy) return null;
    final address = email.trim();
    if (emailError(address) case final message?) {
      error = message;
    } else if (password.trim().isEmpty) {
      error = 'Escribe una contraseña.';
    } else if (confirmation.trim().isEmpty) {
      error = 'Confirma la contraseña.';
    } else if (password != confirmation) {
      error = 'Las contraseñas no coinciden.';
    } else if (!isValidAuthPassword(password)) {
      error = 'La contraseña debe cumplir los requisitos indicados.';
    } else {
      return run(
        () => _repo.register(address, password),
        'Revisa el correo y los requisitos de la contraseña.',
      );
    }
    notifyListeners();
    return null;
  }
}
