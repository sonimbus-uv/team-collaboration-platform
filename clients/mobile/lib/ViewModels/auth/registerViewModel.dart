import '../../data/auth/auth-repository.dart';
import '../../data/auth/google-sign-in.dart';
import '../../data/auth/registration-attempt.dart';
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
        } on Exception catch (e) {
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
    if (!isValidEmailFormat(address)) {
      error = 'Introduce un correo electrónico válido.';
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
