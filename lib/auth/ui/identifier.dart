/// What the first screen's field must hold before anything is sent; the server judges the rest.
bool looksLikeEmail(String typed) {
  final text = typed.trim();
  final at = text.indexOf('@');
  return at > 0 && at < text.length - 1;
}

/// Digits, with the usual separators and an optional leading `+`.
bool looksLikePhone(String typed) =>
    RegExp(r'^\+?[0-9 ()\-.]*[0-9][0-9 ()\-.]*$').hasMatch(typed.trim());

/// Whether the number carries its own country code, so the picker's is not added.
bool hasCountryCode(String typed) => typed.trim().startsWith('+');
