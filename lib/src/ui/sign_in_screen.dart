import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../auth/native_api.dart';
import '../auth/oauth_client.dart';
import '../auth/telegram_app.dart';

enum _Stage {
  starting,
  failed,
  identify,
  password,
  register,
  code,
  secondFactor,
  enrol,
  agreements,
  consent,
  newPassword,
  recoveryCodes,
  refused,
  telegram,
}

/// Signing in on the app's own screens, through the identity server's native sign-in API. It
/// offers what the application's login flow lists (email code, password, phone code, social
/// providers, registration, password reset) and answers whatever the flow asks on the way
/// (a second factor, setting one up, the terms, consent, a new password).
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.notice});

  /// Why the person is here again (their session ended).
  final String? notice;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _newPassword = TextEditingController();

  _Stage _stage = _Stage.starting;
  NativeSignIn? _attempt;
  CodeSent? _sent;
  String? _secondFactor;
  SecondFactorOptions? _factorOptions;
  AuthenticatorSetup? _authenticator;
  AgreementsRequired? _agreements;
  ConsentRequired? _consent;
  String? _resetToken;
  List<String> _recoveryCodes = const [];

  bool _usePhone = false;
  String _channel = 'telegram';
  bool _busy = false;
  bool _showPassword = false;
  bool _needsTerms = false;
  bool _acceptTerms = false;
  String? _error;
  String? _notice;
  int _resendIn = 0;
  Timer? _resendTimer;

  @override
  void initState() {
    super.initState();
    _notice = widget.notice;
    unawaited(_begin());
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    for (final c in [_email, _password, _phone, _code, _firstName, _lastName, _newPassword]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---- the conversation with the server -------------------------------------------------------

  /// Starts (again): a sign-in's handle lasts 30 minutes, and each start reads the flow anew.
  Future<void> _begin() async {
    setState(() {
      _stage = _Stage.starting;
      _error = null;
      _needsTerms = false;
      _acceptTerms = false;
    });
    try {
      final attempt = await AuthScope.read(context).api.start();
      if (!mounted) return;
      final options = attempt.options;
      if (options.phone) {
        _channel = options.phoneChannels.first;
        if (_phone.text.isEmpty) _phone.text = dialCode(options.phoneDefaultCountry);
      }
      setState(() {
        _attempt = attempt;
        _usePhone = options.phone && (_usePhone || !options.email);
        _stage = _Stage.identify;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = describe(e);
      });
    }
  }

  /// Runs one call, and goes where its answer leads.
  Future<void> _run(Future<SignInStep> Function(NativeSignIn attempt) call) async {
    final attempt = _attempt;
    if (attempt == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _go(attempt, await call(attempt));
    } on SignInProblem catch (e) {
      if (e.code == 'request_expired' || e.code == 'request_not_found') {
        await _begin();
        if (mounted) setState(() => _error = 'That took a while. Please try again.');
        return;
      }
      if (mounted) {
        setState(() {
          if (e.code == 'terms_required') _needsTerms = true;
          _error = describe(e);
        });
      }
    } on PlatformException catch (e) {
      // The browser sheet closed before the provider answered: nothing to say.
      if (mounted && e.code != 'CANCELED') setState(() => _error = describe(e));
    } on Object catch (e) {
      if (mounted) setState(() => _error = describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _go(NativeSignIn attempt, SignInStep step) async {
    switch (step) {
      case Authorized(:final recoveryCodes):
        final grant = await attempt.complete(step);
        if (recoveryCodes.isNotEmpty) {
          // Shown once, before the app moves on: the tokens are kept when they are noted.
          setState(() {
            _recoveryCodes = recoveryCodes;
            _pendingGrant = grant;
            _stage = _Stage.recoveryCodes;
          });
          return;
        }
        if (mounted) await AuthScope.read(context).auth.signedIn(grant);
      case CodeSent():
        _sent = step;
        _code.clear();
        _startResendTimer(step.resendAfter);
        setState(() => _stage = _Stage.code);
      case SecondFactorRequired(:final handle):
        final options = await attempt.secondFactorOptions(handle);
        _secondFactor = handle;
        _factorOptions = options;
        _code.clear();
        if (options.enrol) {
          final setup = await attempt.beginAuthenticator(handle);
          setState(() {
            _authenticator = setup;
            _stage = _Stage.enrol;
          });
        } else {
          setState(() => _stage = _Stage.secondFactor);
        }
      case AgreementsRequired():
        setState(() {
          _agreements = step;
          _stage = _Stage.agreements;
        });
      case ConsentRequired():
        setState(() {
          _consent = step;
          _stage = _Stage.consent;
        });
      case PasswordChangeRequired(:final resetToken):
        _newPassword.clear();
        setState(() {
          _resetToken = resetToken;
          _stage = _Stage.newPassword;
        });
      case Refused(:final error, :final description):
        setState(() {
          _stage = _Stage.refused;
          _error = error == 'access_denied'
              ? 'Signing in was stopped.'
              : 'Signing in was refused: ${description ?? error}';
        });
    }
  }

  /// Tokens kept back until the recovery codes are noted.
  TokenGrant? _pendingGrant;

  /// Telegram in the Telegram app when it can be, else in the browser.
  Future<void> _withProvider(SocialProvider provider) async {
    final telegram = AuthScope.read(context).telegram;
    final attempt = _attempt;
    // The Telegram app only when the server takes its token, and gave the nonce it must carry.
    if (provider.kind != 'telegram' ||
        !provider.appTokens ||
        telegram == null ||
        attempt == null ||
        attempt.appNonce.isEmpty) {
      return _run((a) => a.signInWithProvider(provider));
    }
    setState(() {
      _stage = _Stage.telegram;
      _error = null;
      _notice = null;
    });
    final String idToken;
    try {
      idToken = await telegram.idToken(nonce: attempt.appNonce);
    } on TelegramCancelled {
      if (mounted) _to(_Stage.identify);
      return;
    } on TelegramUnavailable {
      if (!mounted) return;
      _to(_Stage.identify);
      return _run((a) => a.signInWithProvider(provider));
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.identify;
          _error = describe(e);
        });
      }
      return;
    }
    if (!mounted) return;
    _to(_Stage.identify);
    await _run((a) => a.providerToken(provider, idToken));
  }

  void _startResendTimer(int seconds) {
    _resendTimer?.cancel();
    _resendIn = seconds;
    if (seconds <= 0) return;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) timer.cancel();
    });
  }

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    if (!_validEmail(email)) return;
    setState(() => _busy = true);
    try {
      await _attempt!.forgotPassword(
        email,
        language: Platform.localeName.split(RegExp('[_-]')).first,
      );
      setState(() {
        _error = null;
        _notice = 'If $email has an account, a link to reset its password is on its way.';
      });
    } on Object catch (e) {
      setState(() => _error = describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    final password = _newPassword.text;
    if (password.length < 8) {
      setState(() => _error = 'Use at least 8 characters.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _attempt!.changePassword(_resetToken!, password);
      _password.text = password;
      if (!mounted) return;
      // The temporary password is gone: sign in with the new one, in a new sign-in.
      await _begin();
      if (mounted) {
        setState(() {
          _stage = _Stage.password;
          _notice = 'Password changed. Sign in with it.';
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _validEmail(String email) {
    final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
    if (!ok) setState(() => _error = 'Type a valid email address.');
    return ok;
  }

  void _to(_Stage stage) => setState(() {
    _error = null;
    _notice = null;
    _stage = stage;
  });

  // ---- the screens ----------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canGoBack = switch (_stage) {
      _Stage.password || _Stage.register || _Stage.code => true,
      _ => false,
    };
    return PopScope(
      canPop: !canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canGoBack) _to(_Stage.identify);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: canGoBack
              ? IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _busy ? null : () => _to(_Stage.identify),
                )
              : null,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  children: [
                    Text(_heading, style: theme.textTheme.headlineSmall),
                    if (_subheading case final sub? when sub.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(sub, style: theme.textTheme.bodyMedium),
                    ],
                    const SizedBox(height: 24),
                    ..._body(),
                    if (_error case final error?) ...[
                      const SizedBox(height: 16),
                      Text(error, style: TextStyle(color: theme.colorScheme.error)),
                    ],
                    if (_notice case final notice?) ...[const SizedBox(height: 16), Text(notice)],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _heading => switch (_stage) {
    _Stage.starting || _Stage.identify =>
      _attempt?.application.name.isNotEmpty ?? false
          ? 'Sign in to ${_attempt!.application.name}'
          : 'Sign in',
    _Stage.failed => 'Could not start signing in',
    _Stage.password => 'Enter your password',
    _Stage.register => 'Create an account',
    _Stage.code =>
      _sent?.byPhone ?? false ? 'Check ${channelName(_sent!.channel!)}' : 'Check your email',
    _Stage.secondFactor => 'Two-step verification',
    _Stage.enrol => 'Set up two-step verification',
    _Stage.agreements => 'Terms',
    _Stage.consent => 'Allow access?',
    _Stage.newPassword => 'Choose a new password',
    _Stage.recoveryCodes => 'Save your recovery codes',
    _Stage.refused => 'Not signed in',
    _Stage.telegram => 'Confirm in Telegram',
  };

  String? get _subheading => switch (_stage) {
    _Stage.identify =>
      _usePhone
          ? 'With your phone number.'
          : (_attempt?.options.email ?? false)
          ? 'With your email.'
          : null,
    _Stage.password => _email.text.trim(),
    _Stage.code => 'We sent a code to ${_sent?.sentTo}.',
    _Stage.secondFactor => 'Enter the code from your authenticator app, or a recovery code.',
    _Stage.enrol => 'Your account needs a second step. Add it to an authenticator app, then enter the code it shows.',
    _Stage.agreements => 'To continue, accept the terms of service and the privacy policy.',
    _Stage.consent => '${_attempt?.application.name ?? 'The app'} would like to:',
    _Stage.newPassword => 'Your password is temporary.',
    _Stage.telegram => 'Telegram opened to ask you to confirm. Come back here once you have.',
    _Stage.recoveryCodes =>
      'Each one signs you in once if you lose your phone. They are not shown again.',
    _ => null,
  };

  Widget _primary(String label, VoidCallback? onPressed) => FilledButton(
    onPressed: _busy ? null : onPressed,
    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
    child: _busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(label),
  );

  Widget _secondary(String label, VoidCallback? onPressed) => OutlinedButton(
    onPressed: _busy ? null : onPressed,
    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
    child: Text(label),
  );

  static const _gap = SizedBox(height: 12);

  List<Widget> _body() => switch (_stage) {
    _Stage.starting => const [Center(child: CircularProgressIndicator())],
    _Stage.failed || _Stage.refused => [_primary('Try again', _begin)],
    _Stage.identify => _identify(),
    _Stage.password => _passwordForm(),
    _Stage.register => _registerForm(),
    _Stage.code => _codeForm(),
    _Stage.secondFactor => _secondFactorForm(),
    _Stage.enrol => _enrolForm(),
    _Stage.agreements => _agreementsForm(),
    _Stage.consent => _consentForm(),
    _Stage.newPassword => _newPasswordForm(),
    _Stage.recoveryCodes => _recoveryCodesView(),
    _Stage.telegram => [
      const Center(child: CircularProgressIndicator()),
      const SizedBox(height: 24),
      _secondary('Cancel', () => AuthScope.read(context).telegram?.cancel()),
    ],
  };

  List<Widget> _identify() {
    final attempt = _attempt!;
    final options = attempt.options;
    if (!options.allowSignIn) return const [Text('Signing in is closed for now.')];
    final usePhone = _usePhone && options.phone;

    void continueWithEmail() {
      final email = _email.text.trim();
      if (!_validEmail(email)) return;
      if (options.emailCode) {
        _run((a) => a.sendEmailCode(email));
      } else {
        _to(_Stage.password);
      }
    }

    void sendPhoneCode() {
      final phone = _phone.text.trim();
      final digits = phone.replaceAll(RegExp(r'\D'), '');
      if (!phone.startsWith('+') || digits.length < 7 || digits.length > 15) {
        setState(() => _error = 'Type the number with its country code, like +996 555 123 456.');
        return;
      }
      _run((a) => a.sendPhoneCode(phone, _channel));
    }

    return [
      if (options.email && options.phone) ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Email'), icon: Icon(Icons.mail_outline)),
            ButtonSegment(value: true, label: Text('Phone'), icon: Icon(Icons.phone_iphone)),
          ],
          selected: {usePhone},
          onSelectionChanged: _busy
              ? null
              : (v) => setState(() {
                  _usePhone = v.first;
                  _error = null;
                }),
        ),
        const SizedBox(height: 20),
      ],
      if (usePhone) ...[
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ()-]'))],
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => sendPhoneCode(),
          decoration: const InputDecoration(
            labelText: 'Phone number',
            hintText: '+996 555 123 456',
          ),
        ),
        if (options.phoneChannels.length > 1) ...[
          _gap,
          SegmentedButton<String>(
            segments: [
              for (final c in options.phoneChannels)
                ButtonSegment(value: c, label: Text(channelName(c))),
            ],
            selected: {_channel},
            onSelectionChanged: _busy ? null : (v) => setState(() => _channel = v.first),
          ),
        ],
        _gap,
        _primary('Send code by ${channelName(_channel)}', sendPhoneCode),
      ] else if (options.email) ...[
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email, AutofillHints.username],
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => continueWithEmail(),
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        _gap,
        _primary(options.emailCode ? 'Continue with email' : 'Continue', continueWithEmail),
        if (options.emailCode && options.password) ...[
          _gap,
          _secondary('Use a password', () {
            if (_validEmail(_email.text.trim())) _to(_Stage.password);
          }),
        ],
      ],
      if (attempt.providers.isNotEmpty) ...[
        if (options.email || options.phone) ...[const SizedBox(height: 24), _orDivider()],
        const SizedBox(height: 12),
        for (final provider in attempt.providers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              onPressed: _busy ? null : () => _withProvider(provider),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              icon: Icon(providerIcon(provider.kind)),
              label: Text('Continue with ${provider.name}'),
            ),
          ),
      ],
      if (attempt.canRegister) ...[
        const SizedBox(height: 16),
        TextButton(
          onPressed: _busy ? null : () => _to(_Stage.register),
          child: const Text('Create an account'),
        ),
      ],
    ];
  }

  Widget _orDivider() => Row(
    children: [
      const Expanded(child: Divider()),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text('or', style: Theme.of(context).textTheme.bodySmall),
      ),
      const Expanded(child: Divider()),
    ],
  );

  Widget _passwordField(
    TextEditingController controller, {
    String label = 'Password',
    bool isNew = false,
    VoidCallback? onSubmitted,
  }) => TextField(
    controller: controller,
    obscureText: !_showPassword,
    autofillHints: [isNew ? AutofillHints.newPassword : AutofillHints.password],
    textInputAction: onSubmitted == null ? TextInputAction.next : TextInputAction.go,
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
    decoration: InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        tooltip: _showPassword ? 'Hide' : 'Show',
        icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _showPassword = !_showPassword),
      ),
    ),
  );

  List<Widget> _passwordForm() {
    void submit() {
      if (_password.text.isEmpty) return;
      TextInput.finishAutofillContext();
      _run((a) => a.password(_email.text.trim(), _password.text));
    }

    return [
      _passwordField(_password, onSubmitted: submit),
      _gap,
      _primary('Sign in', submit),
      if (_attempt!.options.allowPasswordReset)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _busy ? null : _forgotPassword,
            child: const Text('Forgot password?'),
          ),
        ),
    ];
  }

  List<Widget> _registerForm() {
    final application = _attempt!.application;
    void submit() {
      if (!_validEmail(_email.text.trim())) return;
      if (_password.text.length < 8) {
        setState(() => _error = 'Use at least 8 characters for the password.');
        return;
      }
      if (application.hasTerms && !_acceptTerms) {
        setState(() => _error = 'Accept the terms to create your account.');
        return;
      }
      TextInput.finishAutofillContext();
      _run(
        (a) => a.register(
          email: _email.text.trim(),
          password: _password.text,
          firstName: _firstName.text.trim(),
          lastName: _lastName.text.trim(),
          acceptTerms: _acceptTerms,
        ),
      );
    }

    return [
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _firstName,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.givenName],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'First name'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _lastName,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.familyName],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Last name'),
            ),
          ),
        ],
      ),
      _gap,
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        autofillHints: const [AutofillHints.email],
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: 'Email'),
      ),
      _gap,
      _passwordField(_password, isNew: true, onSubmitted: submit),
      if (application.hasTerms) _termsBox(application),
      _gap,
      _primary('Create account', submit),
    ];
  }

  Widget _termsBox(AppInfo application) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    value: _acceptTerms,
    onChanged: (v) => setState(() => _acceptTerms = v ?? false),
    title: const Text('I accept the terms of service and the privacy policy'),
    subtitle: Wrap(
      spacing: 12,
      children: [
        if (application.termsUrl.isNotEmpty) _link('Terms of service', application.termsUrl),
        if (application.privacyUrl.isNotEmpty) _link('Privacy policy', application.privacyUrl),
      ],
    ),
  );

  Widget _link(String label, String url) => InkWell(
    onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        label,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          decoration: TextDecoration.underline,
        ),
      ),
    ),
  );

  List<Widget> _codeForm() {
    final sent = _sent!;
    void prove() {
      final code = _code.text.trim();
      if (code.isEmpty) return;
      _run((a) => a.proveCode(sent, code, acceptTerms: _acceptTerms));
    }

    return [
      _codeField(onSubmitted: prove, digitsOnly: true),
      if (_needsTerms) _termsBox(_attempt!.application),
      _gap,
      _primary('Continue', prove),
      OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: _busy || _resendIn > 0 ? null : () => _run((a) => a.resendCode(sent)),
            child: Text(_resendIn > 0 ? 'Send again in ${_resendIn}s' : 'Send again'),
          ),
          TextButton(
            onPressed: _busy ? null : () => _to(_Stage.identify),
            child: Text(sent.byPhone ? 'Another number' : 'Another address'),
          ),
        ],
      ),
      for (final other in sent.channels.where((c) => c != sent.channel))
        TextButton(
          onPressed: _busy || _resendIn > 0
              ? null
              : () => _run((a) => a.resendCode(sent, channel: other)),
          child: Text('Send by ${channelName(other)} instead'),
        ),
    ];
  }

  Widget _codeField({required VoidCallback onSubmitted, bool digitsOnly = false}) => TextField(
    controller: _code,
    autofocus: true,
    keyboardType: digitsOnly ? TextInputType.number : TextInputType.visiblePassword,
    autocorrect: false,
    autofillHints: const [AutofillHints.oneTimeCode],
    inputFormatters: [if (digitsOnly) FilteringTextInputFormatter.digitsOnly],
    maxLength: digitsOnly ? 8 : 32,
    textInputAction: TextInputAction.go,
    onSubmitted: (_) => onSubmitted(),
    style: digitsOnly ? const TextStyle(fontSize: 24, letterSpacing: 8) : null,
    decoration: const InputDecoration(labelText: 'Code', counterText: ''),
  );

  List<Widget> _secondFactorForm() {
    final handle = _secondFactor!;
    final options = _factorOptions!;
    void verify() {
      final code = _code.text.trim();
      if (code.isNotEmpty) _run((a) => a.secondFactor(handle, code));
    }

    return [
      if (options.acceptsCode) ...[
        _codeField(onSubmitted: verify),
        _gap,
        _primary('Verify', verify),
      ] else
        const Text(
          'Your account only has a passkey as its second step, which this app cannot use yet.',
        ),
      _gap,
      TextButton(
        onPressed: _busy ? null : () => _run((a) => a.leaveSecondFactor(handle)),
        child: const Text('Cancel'),
      ),
    ];
  }

  List<Widget> _enrolForm() {
    final handle = _secondFactor!;
    final setup = _authenticator!;
    void confirm() {
      final code = _code.text.trim();
      if (code.isNotEmpty) _run((a) => a.confirmAuthenticator(handle, code));
    }

    return [
      _secondary('Open authenticator app', () async {
        if (!await launchUrl(Uri.parse(setup.uri), mode: LaunchMode.externalApplication) &&
            mounted) {
          setState(() => _error = 'No authenticator app opened it. Type the key below into one.');
        }
      }),
      _gap,
      Text('Or type this key into it:', style: Theme.of(context).textTheme.bodySmall),
      SelectableText(
        setup.secret,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 16, letterSpacing: 2),
      ),
      TextButton.icon(
        onPressed: () => Clipboard.setData(ClipboardData(text: setup.secret)),
        icon: const Icon(Icons.copy, size: 18),
        label: const Text('Copy key'),
      ),
      const SizedBox(height: 16),
      _codeField(onSubmitted: confirm, digitsOnly: true),
      _gap,
      _primary('Confirm', confirm),
      if (!_factorRequired)
        TextButton(
          onPressed: _busy ? null : () => _run((a) => a.leaveSecondFactor(handle)),
          child: const Text('Not now'),
        ),
    ];
  }

  /// The flow requires the second factor: setting it up cannot be skipped.
  bool get _factorRequired => _factorOptions?.enrol ?? false;

  List<Widget> _agreementsForm() {
    final agreements = _agreements!;
    return [
      if (agreements.termsUrl.isNotEmpty) _link('Read the terms of service', agreements.termsUrl),
      if (agreements.privacyUrl.isNotEmpty) _link('Read the privacy policy', agreements.privacyUrl),
      const SizedBox(height: 16),
      _primary('Accept and continue', () => _run((a) => a.answerAgreements(yes: true))),
      _gap,
      _secondary('Decline', () => _run((a) => a.answerAgreements(yes: false))),
    ];
  }

  List<Widget> _consentForm() => [
    for (final scope in _consent!.scopes)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.check_circle_outline),
        title: Text(scope.description.isNotEmpty ? scope.description : scope.name),
      ),
    const SizedBox(height: 16),
    _primary('Allow', () => _run((a) => a.answerConsent(yes: true))),
    _gap,
    _secondary('Deny', () => _run((a) => a.answerConsent(yes: false))),
  ];

  List<Widget> _newPasswordForm() => [
    _passwordField(_newPassword, label: 'New password', isNew: true, onSubmitted: _changePassword),
    _gap,
    _primary('Set password', _changePassword),
  ];

  List<Widget> _recoveryCodesView() => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          _recoveryCodes.join('\n'),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 16, height: 1.6),
        ),
      ),
    ),
    TextButton.icon(
      onPressed: () => Clipboard.setData(ClipboardData(text: _recoveryCodes.join('\n'))),
      icon: const Icon(Icons.copy, size: 18),
      label: const Text('Copy codes'),
    ),
    _gap,
    _primary('I saved them', () async {
      final grant = _pendingGrant;
      _pendingGrant = null;
      _recoveryCodes = const [];
      await AuthScope.read(context).auth.signedIn(grant!);
    }),
  ];
}

/// What a failure says to the person: the server's own sentence (in their language) where it
/// gave one, plainer words for the network.
String describe(Object error) => switch (error) {
  SignInProblem(code: 'attestation_failed') =>
    'This copy of the app could not prove it is genuine. Install it from the store and try again.',
  SignInProblem(code: 'unauthorized_client' || 'native_sign_in_off') =>
    'Signing in from the app is turned off. Try again later.',
  SignInProblem(status: 429, :final retryAfter) =>
    'Too many attempts. Try again${retryAfter != null ? ' in $retryAfter seconds' : ' later'}.',
  SignInProblem(:final message) => message,
  OAuthError(error: 'invalid_state' || 'invalid_issuer' || 'invalid_id_token') =>
    'The sign-in answer did not pass its checks. Please try again.',
  OAuthError(:final description, :final error) => 'Sign-in failed: ${description ?? error}',
  SocketException() ||
  TimeoutException() ||
  HandshakeException() => 'Could not reach the sign-in server. Check your connection.',
  PlatformException(code: 'CANCELED') => 'Signing in was cancelled.',
  _ => 'Something went wrong: $error',
};

String channelName(String channel) => switch (channel) {
  'telegram' => 'Telegram',
  'whatsapp' => 'WhatsApp',
  _ => channel,
};

IconData providerIcon(String kind) => switch (kind) {
  'telegram' => Icons.send,
  'google' => Icons.g_mobiledata,
  'apple' => Icons.apple,
  _ => Icons.account_circle_outlined,
};

/// The calling code the phone field starts with, for the flow's default country.
String dialCode(String country) => switch (country.toUpperCase()) {
  'KG' => '+996 ',
  'KZ' || 'RU' => '+7 ',
  'UZ' => '+998 ',
  'TJ' => '+992 ',
  'TR' => '+90 ',
  'AE' => '+971 ',
  'US' || 'CA' => '+1 ',
  'GB' => '+44 ',
  'DE' => '+49 ',
  _ => '+',
};
