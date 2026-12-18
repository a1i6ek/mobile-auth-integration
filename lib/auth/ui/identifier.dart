/// What a single "email or phone" field holds, as Google's and Telegram's sign-in read it: an
/// `@` makes an address; digits, with the usual separators and an optional leading `+`, a
/// number. Where the flow offers only one of the two, that is what the field holds.
enum IdentifierKind { none, email, phone }

final _phoneLike = RegExp(r'^\+?[0-9 ()\-.]*[0-9][0-9 ()\-.]*$');

IdentifierKind identifierKind(
  String typed, {
  required bool email,
  required bool phone,
}) {
  final text = typed.trim();
  if (text.isEmpty) return IdentifierKind.none;
  if (email && text.contains('@')) return IdentifierKind.email;
  if (phone && _phoneLike.hasMatch(text)) return IdentifierKind.phone;
  if (email && !phone) return IdentifierKind.email;
  if (phone && !email) return IdentifierKind.phone;
  return IdentifierKind.none;
}

/// Whether the number carries its own country code, so the picker's is not added.
bool hasCountryCode(String typed) => typed.trim().startsWith('+');
