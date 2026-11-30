import 'package:intellipilot/l10n/generated/app_localizations.dart';

/// A validation rule a field value breaks.
enum AuthFieldError { required, email, minLength, maxLength, pattern }

/// Validators that mirror backend `garde` rules so the UI rejects invalid
/// input *before* a round-trip. Server stays authoritative — we never assume
/// validity here.
///
/// Each returns the first rule the value breaks, in the order listed, or
/// `null` when it is valid. Lengths count Unicode code points. A blank value
/// only fails `required`; the other rules skip empty values.
abstract final class AuthValidators {
  /// Email: backend uses `#[garde(email, length(max = 254))]`. RFC-aligned
  /// pattern, close enough for client UX.
  static AuthFieldError? email(String? value) =>
      _check(value, required: true, email: true, max: 254);

  /// Login identifier: email OR username. The backend's `LoginRequest` only
  /// length-checks this field (1..254) and resolves which one it is, so the
  /// client mirrors that rather than forcing an email format.
  static AuthFieldError? loginIdentifier(String? value) =>
      _check(value, required: true, max: 254);

  /// Username: `^[a-zA-Z0-9_.-]+$`, length 3..64.
  static AuthFieldError? username(String? value) =>
      _check(value, required: true, min: 3, max: 64, pattern: _usernamePattern);

  /// Password (client-side floor of 8 characters; backend reruns zxcvbn).
  static AuthFieldError? password(String? value) =>
      _check(value, required: true, min: 8, max: 1024);

  /// Permissive single-field length cap (used for full_name).
  static AuthFieldError? fullName(String? value) => _check(value, max: 256);

  /// Reset token: 1..512 chars. Trim whitespace at the call site.
  static AuthFieldError? resetToken(String? value) =>
      _check(value, required: true, min: 1, max: 512);

  static final RegExp _usernamePattern = RegExp(r'^[a-zA-Z0-9_.-]+$');

  static final RegExp _emailPattern = RegExp(
    r'^(([^<>()[\]\\.,;:\s@\"]+(\.[^<>()[\]\\.,;:\s@\"]+)*)|(\".+\"))@((\[[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\])|(([a-zA-Z\-0-9]+\.)+[a-zA-Z]{2,}))$',
  );

  static AuthFieldError? _check(
    String? value, {
    bool required = false,
    bool email = false,
    int? min,
    int? max,
    RegExp? pattern,
  }) {
    final v = value ?? '';
    if (v.trim().isEmpty) {
      return required ? AuthFieldError.required : null;
    }
    final length = v.runes.length;
    if (email && !_emailPattern.hasMatch(v)) return AuthFieldError.email;
    if (min != null && length < min) return AuthFieldError.minLength;
    if (max != null && length > max) return AuthFieldError.maxLength;
    if (pattern != null && !pattern.hasMatch(v)) return AuthFieldError.pattern;
    return null;
  }
}

/// The message shown for [error]. [tooShort] is the field's own "too short"
/// text (password and username word it differently).
String? authFieldMessage(
  AppLocalizations t,
  AuthFieldError? error, {
  String? tooShort,
}) => switch (error) {
  null => null,
  AuthFieldError.required => t.errFieldRequired,
  AuthFieldError.email => t.errEmailInvalid,
  AuthFieldError.minLength => tooShort ?? t.errFieldRequired,
  AuthFieldError.maxLength => t.errTooLong,
  AuthFieldError.pattern => t.errUsernamePattern,
};
