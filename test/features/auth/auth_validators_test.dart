import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/features/auth/presentation/auth_validators.dart';

void main() {
  group('AuthValidators', () {
    test('email: required, format, max 254', () {
      expect(AuthValidators.email(null), AuthFieldError.required);
      expect(AuthValidators.email('   '), AuthFieldError.required);
      expect(AuthValidators.email('nope'), AuthFieldError.email);
      expect(AuthValidators.email('a@b'), AuthFieldError.email);
      expect(AuthValidators.email('a@example.com'), isNull);
      final long = '${'a' * 250}@example.com';
      expect(AuthValidators.email(long), AuthFieldError.maxLength);
    });

    test('login identifier: any non-blank text up to 254', () {
      expect(AuthValidators.loginIdentifier(''), AuthFieldError.required);
      expect(AuthValidators.loginIdentifier('bob'), isNull);
      expect(
        AuthValidators.loginIdentifier('a' * 255),
        AuthFieldError.maxLength,
      );
    });

    test('username: 3..64 of letters, digits, dot, dash, underscore', () {
      expect(AuthValidators.username(''), AuthFieldError.required);
      expect(AuthValidators.username('ab'), AuthFieldError.minLength);
      expect(AuthValidators.username('a' * 65), AuthFieldError.maxLength);
      expect(AuthValidators.username('bad name'), AuthFieldError.pattern);
      expect(AuthValidators.username('good.name-1_x'), isNull);
    });

    test('password: 8..1024, counted in code points', () {
      expect(AuthValidators.password(''), AuthFieldError.required);
      expect(AuthValidators.password('1234567'), AuthFieldError.minLength);
      expect(AuthValidators.password('12345678'), isNull);
      // Seven emoji are seven code points, not fourteen UTF-16 units.
      expect(AuthValidators.password('😀' * 7), AuthFieldError.minLength);
      expect(AuthValidators.password('a' * 1025), AuthFieldError.maxLength);
    });

    test('full name: optional, max 256', () {
      expect(AuthValidators.fullName(null), isNull);
      expect(AuthValidators.fullName(''), isNull);
      expect(AuthValidators.fullName('Ada'), isNull);
      expect(AuthValidators.fullName('a' * 257), AuthFieldError.maxLength);
    });

    test('reset token: required, max 512', () {
      expect(AuthValidators.resetToken(' '), AuthFieldError.required);
      expect(AuthValidators.resetToken('tok'), isNull);
      expect(AuthValidators.resetToken('a' * 513), AuthFieldError.maxLength);
    });
  });
}
