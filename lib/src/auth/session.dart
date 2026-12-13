import 'dart:convert';

/// A JWT's claims, read without checking it. Only for tokens this app took straight from the
/// token endpoint, to show who is signed in and what they may do: the store API checks every
/// token itself, and the identity server checked the ID token's signature when it issued it.
Map<String, Object?> jwtClaims(String? token) {
  final parts = token?.split('.') ?? const [];
  if (parts.length != 3) return const {};
  try {
    final json = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    return json is Map<String, Object?> ? json : const {};
  } on FormatException {
    return const {};
  }
}

/// A claim holding a list of names; anything else is none.
List<String> claimNames(Object? value) =>
    value is List ? value.whereType<String>().where((name) => name.isNotEmpty).toList() : const [];

/// The tokens of one sign-in. The access token lives only in memory; the refresh and ID tokens
/// are also kept in secure storage (TokenStore) to stay signed in.
class Session {
  const Session({
    required this.accessToken,
    required this.accessExpiresAt,
    required this.refreshToken,
    required this.idToken,
    this.refreshCount = 0,
  });

  final String accessToken;
  final DateTime accessExpiresAt;
  final String? refreshToken;
  final String? idToken;
  final int refreshCount;

  Map<String, Object?> get idClaims => jwtClaims(idToken);
  Map<String, Object?> get accessClaims => jwtClaims(accessToken);

  /// The person's stable id.
  String get subject => (idClaims['sub'] ?? accessClaims['sub'] ?? '') as String;

  List<String> get scopes =>
      ((accessClaims['scope'] as String?) ?? '').split(' ').where((s) => s.isNotEmpty).toList();

  /// This application's roles; never mixed with the global ones.
  List<String> get roles => claimNames(accessClaims['roles'] ?? idClaims['roles']);
  List<String> get globalRoles =>
      claimNames(accessClaims['global_roles'] ?? idClaims['global_roles']);

  bool hasScope(String scope) => scopes.contains(scope);
  bool hasRole(String role) => roles.contains(role);

  bool expiresWithin(Duration margin, DateTime now) => !accessExpiresAt.isAfter(now.add(margin));

  /// The name to greet someone by: name, given and family name, username, email.
  /// How to reach the person, as the ID token says: an email address, else a phone number (a
  /// phone-only or social account may have no address).
  String? get contact {
    final c = idClaims;
    for (final candidate in [c['email'], c['phone_number']]) {
      if (candidate is String && candidate.isNotEmpty) return candidate;
    }
    return null;
  }

  String get displayName {
    final c = idClaims;
    final given = [c['given_name'], c['family_name']].whereType<String>().join(' ').trim();
    for (final candidate in [
      c['name'],
      given,
      c['preferred_username'],
      c['email'],
      c['phone_number'],
    ]) {
      if (candidate is String && candidate.trim().isNotEmpty) return candidate.trim();
    }
    return 'Customer';
  }

  Session refreshed({
    required String accessToken,
    required DateTime accessExpiresAt,
    String? refreshToken,
    String? idToken,
  }) => Session(
    accessToken: accessToken,
    accessExpiresAt: accessExpiresAt,
    // Rotation hands out a new refresh token; keep the old one only if none came.
    refreshToken: refreshToken ?? this.refreshToken,
    idToken: idToken ?? this.idToken,
    refreshCount: refreshCount + 1,
  );

  @override
  String toString() => 'Session(subject: $subject, expires: $accessExpiresAt)'; // never a token
}
