import '../api/auth_failure.dart';
import '../api/models.dart';

/// Where the sign-in stands, and so which screen shows. Every choice it offers comes from the
/// server's answer to the start ([SignInMenu]), never from the app.
sealed class SignInState {
  const SignInState();
}

final class SignInLoading extends SignInState {
  const SignInLoading();
}

/// The first screen: the ways in the flow offers.
final class ChooseMethod extends SignInState {
  const ChooseMethod(this.menu);
  final SignInMenu menu;
}

/// The password for [email].
final class PasswordEntry extends SignInState {
  const PasswordEntry(this.email);
  final String email;
}

final class RegisterEntry extends SignInState {
  const RegisterEntry();
}

/// "Forgot password?": [sent] once the link went (or would have: it answers alike).
final class ForgotPassword extends SignInState {
  const ForgotPassword({this.sent = false});
  final bool sent;
}

final class EmailCodeEntry extends SignInState {
  const EmailCodeEntry(this.challenge);
  final CodeChallenge challenge;
  String get handle => challenge.handle;
}

final class PhoneCodeEntry extends SignInState {
  const PhoneCodeEntry(this.challenge);
  final CodeChallenge challenge;
  String get handle => challenge.handle;
  PhoneChannel get channel => challenge.channel ?? PhoneChannel.unknown;
}

/// The platform's passkey sheet is up.
final class PasskeyPending extends SignInState {
  const PasskeyPending();
}

/// The person has a second factor: [options] say which.
final class SecondFactorEntry extends SignInState {
  const SecondFactorEntry(this.handle, this.options);
  final String handle;
  final SecondFactorOptions options;
}

/// The flow requires a second factor the person has none of: set up an authenticator.
final class EnrolAuthenticator extends SignInState {
  const EnrolAuthenticator(this.handle, this.setup);
  final String handle;
  final AuthenticatorSetup setup;
}

/// Recovery codes, shown once, before the sign-in finishes.
final class RecoveryCodesShown extends SignInState {
  const RecoveryCodesShown(this.codes);
  final List<String> codes;
}

final class AgreementsStep extends SignInState {
  const AgreementsStep({required this.termsUrl, required this.privacyUrl});
  final String termsUrl;
  final String privacyUrl;
}

final class ConsentStep extends SignInState {
  const ConsentStep({required this.application, required this.scopes});
  final PublicApplication application;
  final List<RequestedScope> scopes;
}

/// The password was temporary: set a new one, then sign in again.
final class PasswordChange extends SignInState {
  const PasswordChange(this.resetToken);
  final String resetToken;
}

/// Over without a code (`access_denied`, a declined consent).
final class SignInRefused extends SignInState {
  const SignInRefused({required this.error, this.description = ''});
  final String error;
  final String description;
}

final class SignedIn extends SignInState {
  const SignedIn();
}

/// The sign-in cannot go on (native sign-in off, attestation required, offline at the start).
/// Starting again is the only way on.
final class SignInFailed extends SignInState {
  const SignInFailed(this.failure);
  final AuthFailure failure;
}

/// The start's answer, as the screens read it.
class SignInMenu {
  const SignInMenu(this.start);

  final StartResponse start;

  LoginOptions get login => start.login;
  PublicApplication get application => start.application;

  /// A closed door: nothing else is offered.
  bool get closed => !login.allowSignIn;

  bool get emailCode => !closed && login.has(LoginStep.emailCode);
  bool get password => !closed && login.has(LoginStep.password);
  bool get email => emailCode || password;

  /// Channels the app can name, in the server's order.
  List<PhoneChannel> get phoneChannels => login.phoneChannels
      .where((c) => c != PhoneChannel.unknown)
      .toList(growable: false);
  bool get phone =>
      !closed && login.has(LoginStep.phoneCode) && phoneChannels.isNotEmpty;

  /// A passkey alone: the server offers it with the two-step verification step.
  bool get passkey => !closed && login.has(LoginStep.totp);

  /// In the server's order; only where the flow has its social step.
  List<ProviderOption> get providers =>
      !closed && login.has(LoginStep.social) ? start.providers : const [];

  bool get canRegister =>
      !closed &&
      login.allowRegistration &&
      application.allowRegistration &&
      password;
  bool get canResetPassword => !closed && login.allowPasswordReset && password;

  /// A new account accepts the terms: the box shows where the application has any.
  bool get asksTerms => application.hasTerms;
}
