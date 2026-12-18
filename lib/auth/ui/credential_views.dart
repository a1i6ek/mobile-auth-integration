import 'package:material_ui/material_ui.dart';

import '../flow/sign_in_controller.dart';
import 'auth_text.dart';
import 'sign_in_screen.dart';

class PasswordView extends StatefulWidget {
  const PasswordView({
    super.key,
    required this.controller,
    required this.email,
  });

  final SignInController controller;
  final String email;

  @override
  State<PasswordView> createState() => _PasswordViewState();
}

class _PasswordViewState extends State<PasswordView> {
  late final _email = TextEditingController(text: widget.email);
  final _password = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) return;
    widget.controller.submitPassword(_email.text, _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = widget.controller;
    final menu = c.menu;
    return AuthPage(
      controller: c,
      title: t.signIn,
      children: [
        TextField(
          key: const Key('email-field'),
          controller: _email,
          enabled: !c.busy,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email, AutofillHints.username],
          autocorrect: false,
          decoration: InputDecoration(labelText: t.email),
        ),
        const SizedBox(height: 12),
        PasswordField(
          key: const Key('password-field'),
          controller: _password,
          label: t.password,
          hidden: _hidden,
          enabled: !c.busy,
          autofill: AutofillHints.password,
          onToggle: () => setState(() => _hidden = !_hidden),
          onSubmitted: _submit,
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('password-submit'),
          label: t.signIn,
          busy: c.busy,
          onPressed: _submit,
        ),
        if (menu?.emailCode ?? false)
          TextButton(
            onPressed: c.busy ? null : () => c.sendEmailCode(_email.text),
            child: Text(t.useEmailCode),
          ),
        if (menu?.canResetPassword ?? false)
          TextButton(
            key: const Key('forgot-password'),
            onPressed: c.busy ? null : c.showForgotPassword,
            child: Text(t.forgotPassword),
          ),
      ],
    );
  }
}

class RegisterView extends StatefulWidget {
  const RegisterView({super.key, required this.controller});
  final SignInController controller;

  @override
  State<RegisterView> createState() => _RegisterViewState();
}

class _RegisterViewState extends State<RegisterView> {
  late final _first = TextEditingController(
    text: widget.controller.draft.firstName,
  );
  late final _last = TextEditingController(
    text: widget.controller.draft.lastName,
  );
  late final _email = TextEditingController(
    text: widget.controller.draft.email,
  );
  final _password = TextEditingController();
  bool _hidden = true;
  bool _accepted = false;

  @override
  void dispose() {
    for (final field in [_first, _last, _email, _password]) {
      field.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) return;
    widget.controller.submitRegister(
      email: _email.text,
      password: _password.text,
      firstName: _first.text,
      lastName: _last.text,
      acceptTerms: _accepted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = widget.controller;
    final application = c.menu?.application;
    return AuthPage(
      controller: c,
      title: t.createAccount,
      children: [
        TextField(
          controller: _first,
          enabled: !c.busy,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.givenName],
          decoration: InputDecoration(labelText: t.firstName),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _last,
          enabled: !c.busy,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.familyName],
          decoration: InputDecoration(labelText: t.lastName),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('email-field'),
          controller: _email,
          enabled: !c.busy,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          decoration: InputDecoration(labelText: t.email),
        ),
        const SizedBox(height: 12),
        PasswordField(
          key: const Key('password-field'),
          controller: _password,
          label: t.password,
          hidden: _hidden,
          enabled: !c.busy,
          autofill: AutofillHints.newPassword,
          onToggle: () => setState(() => _hidden = !_hidden),
          onSubmitted: _submit,
        ),
        if (application != null && application.hasTerms)
          TermsCheckbox(
            value: _accepted,
            termsUrl: application.termsUrl,
            privacyUrl: application.privacyUrl,
            onChanged: (v) => setState(() => _accepted = v),
          ),
        const SizedBox(height: 16),
        PrimaryButton(label: t.createAccount, busy: c.busy, onPressed: _submit),
        TextButton(
          onPressed: c.busy ? null : c.back,
          child: Text(t.haveAccount),
        ),
      ],
    );
  }
}

class ForgotPasswordView extends StatefulWidget {
  const ForgotPasswordView({
    super.key,
    required this.controller,
    required this.sent,
  });
  final SignInController controller;
  final bool sent;

  @override
  State<ForgotPasswordView> createState() => _ForgotPasswordViewState();
}

class _ForgotPasswordViewState extends State<ForgotPasswordView> {
  late final _email = TextEditingController(
    text: widget.controller.draft.email,
  );

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = widget.controller;
    if (widget.sent) {
      return AuthPage(
        controller: c,
        title: t.forgotPassword,
        children: [
          Text(t.linkSent, key: const Key('link-sent')),
          const SizedBox(height: 16),
          PrimaryButton(label: t.back, onPressed: c.back),
        ],
      );
    }
    return AuthPage(
      controller: c,
      title: t.forgotPassword,
      children: [
        TextField(
          key: const Key('email-field'),
          controller: _email,
          enabled: !c.busy,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          decoration: InputDecoration(labelText: t.email),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          label: t.sendLink,
          busy: c.busy,
          onPressed: () {
            if (_email.text.trim().isEmpty) return;
            c.submitForgotPassword(
              _email.text,
              language: Localizations.localeOf(context).languageCode,
            );
          },
        ),
      ],
    );
  }
}

class PasswordChangeView extends StatefulWidget {
  const PasswordChangeView({super.key, required this.controller});
  final SignInController controller;

  @override
  State<PasswordChangeView> createState() => _PasswordChangeViewState();
}

class _PasswordChangeViewState extends State<PasswordChangeView> {
  final _password = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    final c = widget.controller;
    void submit() {
      if (_password.text.isNotEmpty) c.changePassword(_password.text);
    }

    return AuthPage(
      controller: c,
      title: t.passwordChangeTitle,
      children: [
        Text(t.passwordChangeBody),
        const SizedBox(height: 16),
        PasswordField(
          controller: _password,
          label: t.newPassword,
          hidden: _hidden,
          enabled: !c.busy,
          autofill: AutofillHints.newPassword,
          onToggle: () => setState(() => _hidden = !_hidden),
          onSubmitted: submit,
        ),
        const SizedBox(height: 16),
        PrimaryButton(label: t.save, busy: c.busy, onPressed: submit),
      ],
    );
  }
}

class PasswordField extends StatelessWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.hidden,
    required this.autofill,
    required this.onToggle,
    required this.onSubmitted,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String label;
  final bool hidden;
  final String autofill;
  final VoidCallback onToggle;
  final VoidCallback onSubmitted;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    obscureText: hidden,
    enableSuggestions: false,
    autocorrect: false,
    keyboardType: TextInputType.visiblePassword,
    autofillHints: [autofill],
    textInputAction: TextInputAction.go,
    onSubmitted: (_) => onSubmitted(),
    decoration: InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        tooltip: label,
        onPressed: onToggle,
        icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
      ),
    ),
  );
}

/// "I accept the terms and the privacy policy", each a link that opens in the browser.
class TermsCheckbox extends StatelessWidget {
  const TermsCheckbox({
    super.key,
    required this.value,
    required this.termsUrl,
    required this.privacyUrl,
    required this.onChanged,
  });

  final bool value;
  final String termsUrl;
  final String privacyUrl;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AuthText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          key: const Key('accept-terms'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: value,
          onChanged: (v) => onChanged(v ?? false),
          title: Text(t.acceptTerms),
        ),
        Wrap(
          spacing: 8,
          children: [
            if (termsUrl.isNotEmpty)
              TextButton(
                onPressed: () => openLink(termsUrl),
                child: Text(t.terms),
              ),
            if (privacyUrl.isNotEmpty)
              TextButton(
                onPressed: () => openLink(privacyUrl),
                child: Text(t.privacy),
              ),
          ],
        ),
      ],
    );
  }
}
