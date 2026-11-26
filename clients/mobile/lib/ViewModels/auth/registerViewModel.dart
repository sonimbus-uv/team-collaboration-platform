import '../../data/auth/auth-repository.dart';
import '../../data/auth/registration-attempt.dart';
import 'registrationActionViewModel.dart';

class RegisterViewModel extends RegistrationActionViewModel {
  RegisterViewModel(this._repo);
  final AuthRepository _repo;

  Future<RegistrationAttempt?> register(
    String email,
    String password,
    String confirmation,
  ) async {
    if (busy) return null;
    final address = email.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      error = 'Introduce un correo electrónico válido.';
    } else if (password != confirmation) {
      error = 'Las contraseñas no coinciden.';
    } else if (password.runes.length < 8 ||
        password.runes.length > 128 ||
        !RegExp(r'\p{Lu}', unicode: true).hasMatch(password) ||
        !RegExp(r'\p{Ll}', unicode: true).hasMatch(password) ||
        !RegExp(r'[0-9]').hasMatch(password) ||
        !RegExp(r'[^\p{L}\p{N}]', unicode: true).hasMatch(password)) {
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
