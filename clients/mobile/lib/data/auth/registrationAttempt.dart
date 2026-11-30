class RegistrationAttempt {
  const RegistrationAttempt(
    this.id,
    this.email,
    this.expiresAt,
    this.emailSent,
  );
  final String id;
  final String email;
  final DateTime expiresAt;
  final bool emailSent;
}
