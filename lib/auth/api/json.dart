import 'dart:convert';

/// A JSON object as the server sent it. Readers never throw on a missing or mistyped field:
/// they answer the empty value, and the caller decides whether that is an error.
typedef JsonObject = Map<String, Object?>;

JsonObject decodeObject(String body) {
  if (body.isEmpty) return const {};
  try {
    final json = jsonDecode(body);
    return json is JsonObject ? json : const {};
  } on FormatException {
    return const {};
  }
}

extension JsonRead on JsonObject {
  String string(String key) => switch (this[key]) {
    final String value => value,
    _ => '',
  };

  bool flag(String key) => this[key] == true;

  int? integer(String key) => switch (this[key]) {
    final num value => value.toInt(),
    _ => null,
  };

  JsonObject object(String key) => switch (this[key]) {
    final JsonObject value => value,
    _ => const {},
  };

  JsonObject? objectOrNull(String key) => switch (this[key]) {
    final JsonObject value => value,
    _ => null,
  };

  List<String> strings(String key) => switch (this[key]) {
    final List<Object?> value => value.whereType<String>().toList(
      growable: false,
    ),
    _ => const [],
  };

  List<JsonObject> objects(String key) => switch (this[key]) {
    final List<Object?> value => value.whereType<JsonObject>().toList(
      growable: false,
    ),
    _ => const [],
  };

  DateTime? time(String key) => DateTime.tryParse(string(key));
}

/// A JWT's claims, read without checking the signature: only for an ID token taken straight
/// from the token endpoint over TLS.
JsonObject jwtClaims(String? token) {
  final parts = token?.split('.') ?? const [];
  if (parts.length != 3) return const {};
  try {
    final json = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return json is JsonObject ? json : const {};
  } on FormatException {
    return const {};
  }
}
