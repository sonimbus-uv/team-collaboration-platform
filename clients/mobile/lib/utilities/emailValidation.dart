final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

bool isValidEmailFormat(String email) =>
    email.length <= 254 && _emailPattern.hasMatch(email);

String? emailError(String? input) {
  final email = input?.trim() ?? '';
  if (email.isEmpty) return 'Escribe tu correo electrónico.';
  if (!isValidEmailFormat(email))
    return 'Introduce un correo electrónico válido.';
  return null;
}
