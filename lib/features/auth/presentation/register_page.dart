import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/auth/domain/auth_repository.dart';
import 'package:intellipilot/features/auth/presentation/auth_validators.dart';
import 'package:intellipilot/features/auth/presentation/cubits/register_cubit.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class RegisterPage extends StatelessWidget {
  const RegisterPage({super.key, this.invitationToken});

  /// Optional `?token=` query param from a platform invitation link.
  final String? invitationToken;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<RegisterCubit>(
      create: (_) => RegisterCubit(getIt<AuthRepository>()),
      child: _RegisterView(invitationToken: invitationToken),
    );
  }
}

class _RegisterView extends StatefulWidget {
  const _RegisterView({this.invitationToken});

  final String? invitationToken;

  @override
  State<_RegisterView> createState() => _RegisterViewState();
}

class _RegisterViewState extends State<_RegisterView> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _fullName = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Invitation links bypass the open-registration check; otherwise bounce to
    // login when self-service signup is disabled so a closed instance has no
    // reachable registration form.
    if (widget.invitationToken == null) {
      unawaited(_guardOpenRegistration());
    }
  }

  Future<void> _guardOpenRegistration() async {
    final res = await getIt<AuthRepository>().authConfig();
    if (!mounted) return;
    res.when(
      ok: (c) {
        if (!c.openRegistration) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).registrationClosedNotice,
              ),
            ),
          );
          context.goNamed('login');
        }
      },
      err: (_) {},
    );
  }

  @override
  void dispose() {
    _email.dispose();
    _username.dispose();
    _fullName.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    unawaited(
      context.read<RegisterCubit>().submit(
        email: _email.text,
        username: _username.text,
        fullName: _fullName.text,
        password: _password.text,
        invitationToken: widget.invitationToken,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.registerTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: BlocConsumer<RegisterCubit, RegisterState>(
              listener: (context, state) {
                if (state is RegisterSucceeded) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(t.registerSuccessSnack)),
                  );
                  context.goNamed('login');
                }
              },
              builder: (context, state) {
                final busy = state is RegisterSubmitting;
                return Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUnfocus,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: t.fieldEmail,
                          prefixIcon: const Icon(Icons.alternate_email),
                        ),
                        validator: (v) =>
                            authFieldMessage(t, AuthValidators.email(v)),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _username,
                        decoration: InputDecoration(
                          labelText: t.fieldUsername,
                          prefixIcon: const Icon(Icons.person_outline),
                          helperText: t.fieldUsernameHint,
                        ),
                        validator: (v) => authFieldMessage(
                          t,
                          AuthValidators.username(v),
                          tooShort: t.errUsernameTooShort,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _fullName,
                        decoration: InputDecoration(
                          labelText: t.fieldFullName,
                          prefixIcon: const Icon(Icons.badge_outlined),
                        ),
                        validator: (v) =>
                            authFieldMessage(t, AuthValidators.fullName(v)),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: t.fieldPassword,
                          prefixIcon: const Icon(Icons.lock_outline),
                          helperText: t.fieldPasswordHint,
                        ),
                        validator: (v) => authFieldMessage(
                          t,
                          AuthValidators.password(v),
                          tooShort: t.errPasswordMinLength,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: busy ? null : _submit,
                        child: busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(t.actionRegister),
                      ),
                      const SizedBox(height: 16),
                      if (state is RegisterFailed)
                        _RegisterErrorBanner(failure: state.failure),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _RegisterErrorBanner extends StatelessWidget {
  const _RegisterErrorBanner({required this.failure});
  final AppFailure failure;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context).colorScheme;
    // Some platform-invite / closed-registration cases come back as
    // ForbiddenFailure with a problem.type slug; surface a precise message.
    final problemType = failure.problem?.type;
    final message = switch (problemType) {
      'registration_closed' =>
        'Registration is invite-only. Ask your administrator for an invitation link.',
      'invitation_invalid' =>
        'This invitation link is not recognised. Ask your administrator for a new one.',
      'invitation_consumed' =>
        'This invitation has already been used or has expired. Ask your administrator for a new one.',
      'invitation_email_mismatch' =>
        'The email you entered does not match the invitation. Use the email the invitation was sent to.',
      _ => switch (failure) {
        ConflictFailure() => t.errEmailOrUsernameTaken,
        ValidationFailure() => t.errWeakPassword,
        NetworkFailure() => t.errNetwork,
        ServerFailure() => t.errServer,
        _ => t.errUnknown,
      },
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: theme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: theme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
