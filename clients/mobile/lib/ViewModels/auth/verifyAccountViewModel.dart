import '../../utilities/codeValidation.dart';
import '../../data/auth/auth-repository.dart';
import '../../data/auth/registration-attempt.dart';
import 'registrationActionViewModel.dart';

class VerifyAccountViewModel extends RegistrationActionViewModel {
  VerifyAccountViewModel(this._repo, this._attempt) {
    if (!_attempt.emailSent)
      info = 'No se pudo enviar el código. Solicita un reenvío.';
  }
  final AuthRepository _repo;
  RegistrationAttempt _attempt;
  String get email => _attempt.email;
  String? info;

  Future<bool> verify(String input) async {
    if (busy) return false;
    info = null;
    final code = input.trim();
    if (!isValidAuthCode(code)) {
      error = 'Introduce el código de 8 dígitos.';
      notifyListeners();
      return false;
    }
    return await run(() async {
          await _repo.verifyEmail(_attempt.id, code);
          return true;
        }, 'El código es incorrecto o ha caducado.') ??
        false;
  }

  Future<void> resend() async {
    if (busy) return;
    info = null;
    await run(() async {
      _attempt = await _repo.resendVerification(_attempt);
      info = _attempt.emailSent
          ? 'Revisa tu correo y usa el código más reciente.'
          : 'No se pudo enviar el código. Inténtalo más tarde.';
      return true;
    }, 'El intento ya no es válido. Vuelve a registrarte.');
  }
}
