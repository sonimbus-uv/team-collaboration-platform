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

  Map<String, Object> toJson() => {
    'id': id,
    'email': email,
    'expires_at': expiresAt.toUtc().toIso8601String(),
  };

  static RegistrationAttempt? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final email = json['email'];
    final expiresAt = DateTime.tryParse('${json['expires_at']}');
    if (id is! String || email is! String || expiresAt == null) return null;
    return RegistrationAttempt(id, email, expiresAt, true);
  }
}
