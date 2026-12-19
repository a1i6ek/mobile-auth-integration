import '../api/json.dart';
import '../flow/ports.dart';

/// The person's number or address, whichever they signed in with; else the number, then the
/// address (a social account may have either, or neither).
String? contactOf(JsonObject claims, SignedInWith via) {
  final phone = claims['phone_number'];
  final email = claims['email'];
  final order = via == SignedInWith.email ? [email, phone] : [phone, email];
  for (final candidate in order) {
    if (candidate is String && candidate.isNotEmpty) return candidate;
  }
  return null;
}

/// A claim holding a list of names; anything else is none.
List<String> claimNames(Object? value) => value is List
    ? value.whereType<String>().where((name) => name.isNotEmpty).toList()
    : const [];

/// The tokens of one sign-in. The access token lives only in memory; the refresh and ID tokens
/// are kept in secure storage too (TokenStore), to stay signed in. A session restored from
/// storage has no access token yet ([accessToken] empty, already expired).
class Session {
  const Session({
    required this.accessToken,
    required this.accessExpiresAt,
    required this.refreshToken,
    required this.idToken,
    this.refreshCount = 0,
    this.signedInWith = SignedInWith.other,
  });

  final String accessToken;
  final DateTime accessExpiresAt;
  final String? refreshToken;
  final String? idToken;
  final int refreshCount;
  final SignedInWith signedInWith;

  JsonObject get idClaims => jwtClaims(idToken);
  JsonObject get accessClaims => jwtClaims(accessToken);

  /// The person's stable id.
  String get subject =>
      (idClaims['sub'] ?? accessClaims['sub'] ?? '') as String;

  List<String> get scopes => ((accessClaims['scope'] as String?) ?? '')
      .split(' ')
      .where((s) => s.isNotEmpty)
      .toList();

  /// This application's roles; never mixed with the global ones.
  List<String> get roles =>
      claimNames(accessClaims['roles'] ?? idClaims['roles']);
  List<String> get globalRoles =>
      claimNames(accessClaims['global_roles'] ?? idClaims['global_roles']);

  bool hasScope(String scope) => scopes.contains(scope);
  bool hasRole(String role) => roles.contains(role);

  bool expiresWithin(Duration margin, DateTime now) =>
      !accessExpiresAt.isAfter(now.add(margin));

  /// The number or address the person signed in with, as the ID token says ([contactOf]).
  String? get contact => contactOf(idClaims, signedInWith);

  /// The name to greet someone by: name, given and family name, username, email.
  String get displayName {
    final c = idClaims;
    final given = [
      c['given_name'],
      c['family_name'],
    ].whereType<String>().join(' ').trim();
    for (final candidate in [
      c['name'],
      given,
      c['preferred_username'],
      contact,
    ]) {
      if (candidate is String && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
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
    signedInWith: signedInWith,
  );

  @override
  String toString() => 'Session(subject: $subject, expires: $accessExpiresAt)'; // never a token
}
