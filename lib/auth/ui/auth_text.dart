import 'package:material_ui/material_ui.dart';

import '../api/auth_failure.dart';
import '../api/models.dart';

/// The sign-in screens' text in English, Russian and Kyrgyz, as the server ships its own.
/// Sentences read right with any number (no plural forms). A credential error is always the
/// app's own sentence, never the server's.
class AuthText {
  const AuthText._(this._t);

  final Map<_K, String> _t;

  static const supported = [Locale('en'), Locale('ru'), Locale('ky')];

  static AuthText of(BuildContext context) =>
      forLanguage(Localizations.localeOf(context).languageCode);

  static AuthText forLanguage(String code) => switch (code) {
    'ru' => const AuthText._(_ru),
    'ky' => const AuthText._(_ky),
    _ => const AuthText._(_en),
  };

  String _(_K key) => _t[key] ?? _en[key]!;

  String get signIn => _(_K.signIn);
  String get continueLabel => _(_K.continueLabel);
  String get email => _(_K.email);
  String get phone => _(_K.phone);
  String get password => _(_K.password);
  String get newPassword => _(_K.newPassword);
  String get firstName => _(_K.firstName);
  String get lastName => _(_K.lastName);
  String get usePassword => _(_K.usePassword);
  String get useEmailCode => _(_K.useEmailCode);
  String get forgotPassword => _(_K.forgotPassword);
  String get createAccount => _(_K.createAccount);
  String get haveAccount => _(_K.haveAccount);
  String get sendLink => _(_K.sendLink);
  String get linkSent => _(_K.linkSent);
  String get back => _(_K.back);
  String get orContinueWith => _(_K.orContinueWith);
  String continueWith(String name) =>
      _(_K.continueWith).replaceAll('{name}', name);
  String get passkey => _(_K.passkey);
  String get country => _(_K.country);
  String get useEmailInstead => _(_K.useEmailInstead);
  String get usePhoneInstead => _(_K.usePhoneInstead);
  String get emailInvalid => _(_K.emailInvalid);
  String get phoneInvalid => _(_K.phoneInvalid);
  String signInTo(String app) => _(_K.signInTo).replaceAll('{app}', app);
  String get searchCountry => _(_K.searchCountry);
  String codeSentTo(String to) => _(_K.codeSentTo).replaceAll('{to}', to);
  String get code => _(_K.code);
  String get resend => _(_K.resend);
  String resendIn(int seconds) =>
      _(_K.resendIn).replaceAll('{seconds}', '$seconds');
  String attemptsLeft(int count) =>
      _(_K.attemptsLeft).replaceAll('{count}', '$count');
  String sendBy(PhoneChannel channel) =>
      _(_K.sendBy).replaceAll('{channel}', channelName(channel));
  String channelName(PhoneChannel channel) => switch (channel) {
    PhoneChannel.telegram => 'Telegram',
    PhoneChannel.whatsapp => 'WhatsApp',
    PhoneChannel.unknown => '',
  };
  String get acceptTerms => _(_K.acceptTerms);
  String get terms => _(_K.terms);
  String get privacy => _(_K.privacy);
  String get verify => _(_K.verify);
  String get secondFactorTitle => _(_K.secondFactorTitle);
  String get authenticatorCode => _(_K.authenticatorCode);
  String get recoveryCode => _(_K.recoveryCode);
  String get useRecoveryCode => _(_K.useRecoveryCode);
  String get useAuthenticator => _(_K.useAuthenticator);
  String get usePasskey => _(_K.usePasskey);
  String get notNow => _(_K.notNow);
  String get enrolTitle => _(_K.enrolTitle);
  String get enrolBody => _(_K.enrolBody);
  String get secret => _(_K.secret);
  String get openAuthenticator => _(_K.openAuthenticator);
  String get copy => _(_K.copy);
  String get copied => _(_K.copied);
  String get recoveryTitle => _(_K.recoveryTitle);
  String get recoveryBody => _(_K.recoveryBody);
  String get savedThem => _(_K.savedThem);
  String get agreementsTitle => _(_K.agreementsTitle);
  String get agreementsBody => _(_K.agreementsBody);
  String get accept => _(_K.accept);
  String get decline => _(_K.decline);
  String consentTitle(String app) =>
      _(_K.consentTitle).replaceAll('{app}', app);
  String get allow => _(_K.allow);
  String get deny => _(_K.deny);
  String get passwordChangeTitle => _(_K.passwordChangeTitle);
  String get passwordChangeBody => _(_K.passwordChangeBody);
  String get save => _(_K.save);
  String get refusedTitle => _(_K.refusedTitle);
  String get refusedBody => _(_K.refusedBody);
  String get tryAgain => _(_K.tryAgain);
  String get closedTitle => _(_K.closedTitle);
  String get closedBody => _(_K.closedBody);
  String get failedTitle => _(_K.failedTitle);
  String get waiting => _(_K.waiting);
  String get cancel => _(_K.cancel);

  /// What the person reads for a failure.
  String failure(AuthFailure failure) => switch (failure) {
    InvalidCredentials() => _(_K.invalidCredentials),
    CodeInvalid() => _(_K.codeInvalid),
    CodeExpired() => _(_K.codeExpired),
    Throttled(:final retryAfter?) => _(
      _K.throttledFor,
    ).replaceAll('{seconds}', '$retryAfter'),
    Throttled() => _(_K.throttled),
    PasswordNotOffered() => _(_K.passwordNotOffered),
    NativeSignInOff() => _(_K.nativeSignInOff),
    AttestationFailed() => _(_K.attestationFailed),
    RequestExpired() => _(_K.requestExpired),
    InvalidGrant() => _(_K.sessionEnded),
    PasswordRejected(code: 'password_too_short', :final minLength) => _(
      _K.passwordTooShort,
    ).replaceAll('{min}', '${minLength ?? 12}'),
    PasswordRejected(code: 'password_breached') => _(_K.passwordBreached),
    PasswordRejected() => _(_K.passwordRejected),
    ResetInvalid() => _(_K.resetInvalid),
    RegistrationClosed() => _(_K.registrationClosed),
    EmailTaken() => _(_K.emailTaken),
    TermsRequired() => _(_K.termsRequired),
    AccountBlocked() => _(_K.accountBlocked),
    SignInClosed() => _(_K.closedBody),
    PhoneRefused(code: 'phone_invalid') => _(_K.phoneInvalid),
    PhoneRefused(code: 'phone_country_not_allowed') => _(_K.phoneCountry),
    PhoneRefused() => _(_K.phoneUndeliverable),
    PasskeyFailed() => _(_K.passkeyFailed),
    TwoStepNotOffered() => _(_K.passkeyFailed),
    ProviderAppFailed() => _(_K.providerAppFailed),
    NetworkFailure() => _(_K.network),
    ServerFailure() => _(_K.server),
    UnexpectedAnswer() => _(_K.unexpected),
    Cancelled() => '',
    UnknownFailure(:final code) => _(_K.unknown).replaceAll('{code}', code),
  };
}

enum _K {
  useEmailInstead,
  usePhoneInstead,
  emailInvalid,
  signInTo,
  searchCountry,
  providerAppFailed,
  signIn,
  continueLabel,
  email,
  phone,
  password,
  newPassword,
  firstName,
  lastName,
  usePassword,
  useEmailCode,
  forgotPassword,
  createAccount,
  haveAccount,
  sendLink,
  linkSent,
  back,
  orContinueWith,
  continueWith,
  passkey,
  country,
  codeSentTo,
  code,
  resend,
  resendIn,
  attemptsLeft,
  sendBy,
  acceptTerms,
  terms,
  privacy,
  verify,
  secondFactorTitle,
  authenticatorCode,
  recoveryCode,
  useRecoveryCode,
  useAuthenticator,
  usePasskey,
  notNow,
  enrolTitle,
  enrolBody,
  secret,
  openAuthenticator,
  copy,
  copied,
  recoveryTitle,
  recoveryBody,
  savedThem,
  agreementsTitle,
  agreementsBody,
  accept,
  decline,
  consentTitle,
  allow,
  deny,
  passwordChangeTitle,
  passwordChangeBody,
  save,
  refusedTitle,
  refusedBody,
  tryAgain,
  closedTitle,
  closedBody,
  failedTitle,
  waiting,
  cancel,
  invalidCredentials,
  codeInvalid,
  codeExpired,
  throttled,
  throttledFor,
  passwordNotOffered,
  nativeSignInOff,
  attestationFailed,
  requestExpired,
  sessionEnded,
  passwordTooShort,
  passwordBreached,
  passwordRejected,
  resetInvalid,
  registrationClosed,
  emailTaken,
  termsRequired,
  accountBlocked,
  phoneInvalid,
  phoneCountry,
  phoneUndeliverable,
  passkeyFailed,
  network,
  server,
  unexpected,
  unknown,
}

const _en = {
  _K.signIn: 'Sign in',
  _K.useEmailInstead: 'Use email instead',
  _K.usePhoneInstead: 'Use a phone number instead',
  _K.emailInvalid: 'Enter an email address',
  _K.signInTo: 'to continue to {app}',
  _K.searchCountry: 'Search',
  _K.continueLabel: 'Continue',
  _K.email: 'Email',
  _K.phone: 'Phone number',
  _K.password: 'Password',
  _K.newPassword: 'New password',
  _K.firstName: 'First name',
  _K.lastName: 'Last name',
  _K.usePassword: 'Use my password instead',
  _K.useEmailCode: 'Email me a code instead',
  _K.forgotPassword: 'Forgot password?',
  _K.createAccount: 'Create an account',
  _K.haveAccount: 'I already have an account',
  _K.sendLink: 'Send a reset link',
  _K.linkSent: 'If an account uses this address, a link to reset its password is on its way.',
  _K.back: 'Back',
  _K.orContinueWith: 'or',
  _K.continueWith: 'Continue with {name}',
  _K.passkey: 'Sign in with a passkey',
  _K.country: 'Country',
  _K.codeSentTo: 'Enter the code sent to {to}',
  _K.code: 'Code',
  _K.resend: 'Send another code',
  _K.resendIn: 'Another code in {seconds} s',
  _K.attemptsLeft: 'Attempts left: {count}',
  _K.sendBy: 'Send by {channel}',
  _K.acceptTerms: 'I accept the terms and the privacy policy',
  _K.terms: 'Terms',
  _K.privacy: 'Privacy policy',
  _K.verify: 'Verify',
  _K.secondFactorTitle: 'Two-step verification',
  _K.authenticatorCode: 'Code from your authenticator app',
  _K.recoveryCode: 'Recovery code',
  _K.useRecoveryCode: 'Use a recovery code',
  _K.useAuthenticator: 'Use my authenticator app',
  _K.usePasskey: 'Use a passkey',
  _K.notNow: 'Not now',
  _K.enrolTitle: 'Set up two-step verification',
  _K.enrolBody:
      'Add this account to an authenticator app, then enter the code it shows.',
  _K.secret: 'Setup key',
  _K.openAuthenticator: 'Open in authenticator app',
  _K.copy: 'Copy',
  _K.copied: 'Copied',
  _K.recoveryTitle: 'Save your recovery codes',
  _K.recoveryBody: 'Each one signs you in once if you lose your authenticator. They are shown only now.',
  _K.savedThem: 'I have saved them',
  _K.agreementsTitle: 'Before you continue',
  _K.agreementsBody:
      'Read and accept the terms and the privacy policy to continue.',
  _K.accept: 'Accept',
  _K.decline: 'Decline',
  _K.consentTitle: '{app} asks for access',
  _K.allow: 'Allow',
  _K.deny: 'Deny',
  _K.passwordChangeTitle: 'Choose a new password',
  _K.passwordChangeBody:
      'Your password was temporary. Set your own to continue.',
  _K.save: 'Save',
  _K.refusedTitle: 'Not signed in',
  _K.refusedBody: 'The sign-in was not completed.',
  _K.tryAgain: 'Try again',
  _K.closedTitle: 'Sign-in is closed',
  _K.closedBody: 'Signing in is not available right now.',
  _K.failedTitle: 'Could not sign in',
  _K.waiting: 'Waiting for confirmation…',
  _K.cancel: 'Cancel',
  _K.invalidCredentials: 'The email or password is incorrect.',
  _K.codeInvalid: 'That code is not right. Check it and try again.',
  _K.codeExpired: 'That code can no longer be used. Ask for another.',
  _K.throttled: 'Too many attempts. Wait a little and try again.',
  _K.throttledFor: 'Too many attempts. Try again in {seconds} s.',
  _K.passwordNotOffered: 'Signing in with a password is not available.',
  _K.nativeSignInOff: 'Signing in from the app is turned off.',
  _K.attestationFailed: 'This app could not be verified on this device. Update it from the store.',
  _K.requestExpired: 'The sign-in took too long, so it started again.',
  _K.sessionEnded: 'Your session ended. Sign in again.',
  _K.passwordTooShort: 'Use at least {min} characters.',
  _K.passwordBreached:
      'This password has appeared in a data breach. Choose another.',
  _K.passwordRejected: 'This password cannot be used. Choose another.',
  _K.resetInvalid: 'This password change has expired. Sign in again.',
  _K.registrationClosed: 'New accounts cannot be created here.',
  _K.emailTaken:
      'This address cannot be used for a new account. Try signing in.',
  _K.termsRequired: 'Accept the terms to create an account.',
  _K.accountBlocked: 'This account is blocked.',
  _K.phoneInvalid: 'That phone number is not valid.',
  _K.phoneCountry: 'Numbers from this country cannot sign in.',
  _K.phoneUndeliverable: 'A code could not be sent there. Try another way.',
  _K.passkeyFailed: 'The passkey could not be used.',
  _K.providerAppFailed: 'Couldn\'t sign in with this provider on this device. Try again, or choose another way in.',
  _K.network: 'No connection to the server. Check your internet and try again.',
  _K.server: 'The server could not answer. Try again later.',
  _K.unexpected: 'Something went wrong with this sign-in. Start again.',
  _K.unknown: 'The sign-in could not continue ({code}).',
};

const _ru = {
  _K.signIn: 'Вход',
  _K.useEmailInstead: 'Войти по почте',
  _K.usePhoneInstead: 'Войти по номеру телефона',
  _K.emailInvalid: 'Введите адрес почты',
  _K.signInTo: 'чтобы перейти в {app}',
  _K.searchCountry: 'Поиск',
  _K.continueLabel: 'Продолжить',
  _K.email: 'Электронная почта',
  _K.phone: 'Номер телефона',
  _K.password: 'Пароль',
  _K.newPassword: 'Новый пароль',
  _K.firstName: 'Имя',
  _K.lastName: 'Фамилия',
  _K.usePassword: 'Войти с паролем',
  _K.useEmailCode: 'Прислать код на почту',
  _K.forgotPassword: 'Забыли пароль?',
  _K.createAccount: 'Создать аккаунт',
  _K.haveAccount: 'У меня уже есть аккаунт',
  _K.sendLink: 'Отправить ссылку',
  _K.linkSent: 'Если этот адрес принадлежит аккаунту, на него отправлена ссылка для смены пароля.',
  _K.back: 'Назад',
  _K.orContinueWith: 'или',
  _K.continueWith: 'Продолжить с {name}',
  _K.passkey: 'Войти с ключом доступа',
  _K.country: 'Страна',
  _K.codeSentTo: 'Введите код, отправленный на {to}',
  _K.code: 'Код',
  _K.resend: 'Отправить код ещё раз',
  _K.resendIn: 'Новый код через {seconds} с',
  _K.attemptsLeft: 'Осталось попыток: {count}',
  _K.sendBy: 'Отправить через {channel}',
  _K.acceptTerms: 'Я принимаю условия и политику конфиденциальности',
  _K.terms: 'Условия',
  _K.privacy: 'Политика конфиденциальности',
  _K.verify: 'Подтвердить',
  _K.secondFactorTitle: 'Двухэтапная проверка',
  _K.authenticatorCode: 'Код из приложения-аутентификатора',
  _K.recoveryCode: 'Код восстановления',
  _K.useRecoveryCode: 'Ввести код восстановления',
  _K.useAuthenticator: 'Использовать аутентификатор',
  _K.usePasskey: 'Использовать ключ доступа',
  _K.notNow: 'Не сейчас',
  _K.enrolTitle: 'Настройте двухэтапную проверку',
  _K.enrolBody: 'Добавьте аккаунт в приложение-аутентификатор и введите код, который оно покажет.',
  _K.secret: 'Ключ настройки',
  _K.openAuthenticator: 'Открыть в аутентификаторе',
  _K.copy: 'Скопировать',
  _K.copied: 'Скопировано',
  _K.recoveryTitle: 'Сохраните коды восстановления',
  _K.recoveryBody: 'Каждый код однократно впустит вас, если аутентификатор потеряется. Они показываются только сейчас.',
  _K.savedThem: 'Я их сохранил(а)',
  _K.agreementsTitle: 'Прежде чем продолжить',
  _K.agreementsBody:
      'Прочитайте и примите условия и политику конфиденциальности.',
  _K.accept: 'Принять',
  _K.decline: 'Отклонить',
  _K.consentTitle: '{app} запрашивает доступ',
  _K.allow: 'Разрешить',
  _K.deny: 'Запретить',
  _K.passwordChangeTitle: 'Придумайте новый пароль',
  _K.passwordChangeBody:
      'Ваш пароль был временным. Задайте свой, чтобы продолжить.',
  _K.save: 'Сохранить',
  _K.refusedTitle: 'Вход не выполнен',
  _K.refusedBody: 'Вход не был завершён.',
  _K.tryAgain: 'Попробовать снова',
  _K.closedTitle: 'Вход закрыт',
  _K.closedBody: 'Сейчас войти нельзя.',
  _K.failedTitle: 'Не удалось войти',
  _K.waiting: 'Ждём подтверждения…',
  _K.cancel: 'Отмена',
  _K.invalidCredentials: 'Неверная почта или пароль.',
  _K.codeInvalid: 'Код неверный. Проверьте его и попробуйте снова.',
  _K.codeExpired: 'Этот код больше не действует. Запросите новый.',
  _K.throttled: 'Слишком много попыток. Подождите немного и попробуйте снова.',
  _K.throttledFor: 'Слишком много попыток. Повторите через {seconds} с.',
  _K.passwordNotOffered: 'Вход по паролю недоступен.',
  _K.nativeSignInOff: 'Вход из приложения отключён.',
  _K.attestationFailed: 'Не удалось проверить приложение на этом устройстве. Обновите его из магазина.',
  _K.requestExpired: 'Вход занял слишком много времени и начат заново.',
  _K.sessionEnded: 'Сеанс завершён. Войдите снова.',
  _K.passwordTooShort: 'Не меньше {min} символов.',
  _K.passwordBreached:
      'Этот пароль встречался в утечках данных. Выберите другой.',
  _K.passwordRejected: 'Этот пароль нельзя использовать. Выберите другой.',
  _K.resetInvalid: 'Смена пароля просрочена. Войдите снова.',
  _K.registrationClosed: 'Создать новый аккаунт здесь нельзя.',
  _K.emailTaken:
      'Этот адрес нельзя использовать для нового аккаунта. Попробуйте войти.',
  _K.termsRequired: 'Примите условия, чтобы создать аккаунт.',
  _K.accountBlocked: 'Аккаунт заблокирован.',
  _K.phoneInvalid: 'Неверный номер телефона.',
  _K.phoneCountry: 'Номера этой страны не могут входить.',
  _K.phoneUndeliverable: 'Не удалось отправить код. Попробуйте другой способ.',
  _K.passkeyFailed: 'Не удалось использовать ключ доступа.',
  _K.providerAppFailed: 'Не удалось войти через этого провайдера на этом устройстве. Попробуйте снова или выберите другой способ.',
  _K.network: 'Нет связи с сервером. Проверьте интернет и попробуйте снова.',
  _K.server: 'Сервер не ответил. Попробуйте позже.',
  _K.unexpected: 'Со входом что-то пошло не так. Начните заново.',
  _K.unknown: 'Вход не может продолжиться ({code}).',
};

const _ky = {
  _K.signIn: 'Кирүү',
  _K.useEmailInstead: 'Почта менен кирүү',
  _K.usePhoneInstead: 'Телефон номери менен кирүү',
  _K.emailInvalid: 'Почтанын дарегин жазыңыз',
  _K.signInTo: '{app} колдонмосуна өтүү үчүн',
  _K.searchCountry: 'Издөө',
  _K.continueLabel: 'Улантуу',
  _K.email: 'Электрондук почта',
  _K.phone: 'Телефон номери',
  _K.password: 'Сырсөз',
  _K.newPassword: 'Жаңы сырсөз',
  _K.firstName: 'Аты',
  _K.lastName: 'Фамилиясы',
  _K.usePassword: 'Сырсөз менен кирүү',
  _K.useEmailCode: 'Почтага код жөнөтүү',
  _K.forgotPassword: 'Сырсөздү унуттуңузбу?',
  _K.createAccount: 'Аккаунт түзүү',
  _K.haveAccount: 'Менде аккаунт бар',
  _K.sendLink: 'Шилтеме жөнөтүү',
  _K.linkSent: 'Бул дарек аккаунтка таандык болсо, ага сырсөздү алмаштыруу шилтемеси жөнөтүлдү.',
  _K.back: 'Артка',
  _K.orContinueWith: 'же',
  _K.continueWith: '{name} аркылуу улантуу',
  _K.passkey: 'Кирүү ачкычы менен кирүү',
  _K.country: 'Өлкө',
  _K.codeSentTo: '{to} дарегине жөнөтүлгөн кодду киргизиңиз',
  _K.code: 'Код',
  _K.resend: 'Кодду кайра жөнөтүү',
  _K.resendIn: 'Жаңы код {seconds} сек. кийин',
  _K.attemptsLeft: 'Калган аракеттер: {count}',
  _K.sendBy: '{channel} аркылуу жөнөтүү',
  _K.acceptTerms: 'Шарттарды жана купуялык саясатын кабыл алам',
  _K.terms: 'Шарттар',
  _K.privacy: 'Купуялык саясаты',
  _K.verify: 'Ырастоо',
  _K.secondFactorTitle: 'Эки баскычтуу текшерүү',
  _K.authenticatorCode: 'Аутентификатор колдонмосундагы код',
  _K.recoveryCode: 'Калыбына келтирүү коду',
  _K.useRecoveryCode: 'Калыбына келтирүү кодун киргизүү',
  _K.useAuthenticator: 'Аутентификаторду колдонуу',
  _K.usePasskey: 'Кирүү ачкычын колдонуу',
  _K.notNow: 'Азыр эмес',
  _K.enrolTitle: 'Эки баскычтуу текшерүүнү орнотуңуз',
  _K.enrolBody: 'Аккаунтту аутентификатор колдонмосуна кошуп, ал көрсөткөн кодду киргизиңиз.',
  _K.secret: 'Орнотуу ачкычы',
  _K.openAuthenticator: 'Аутентификатордо ачуу',
  _K.copy: 'Көчүрүү',
  _K.copied: 'Көчүрүлдү',
  _K.recoveryTitle: 'Калыбына келтирүү коддорун сактаңыз',
  _K.recoveryBody: 'Аутентификатор жоголсо, ар бир код бир жолу киргизет. Алар азыр гана көрсөтүлөт.',
  _K.savedThem: 'Мен аларды сактадым',
  _K.agreementsTitle: 'Улантуудан мурун',
  _K.agreementsBody: 'Шарттарды жана купуялык саясатын окуп, кабыл алыңыз.',
  _K.accept: 'Кабыл алуу',
  _K.decline: 'Баш тартуу',
  _K.consentTitle: '{app} уруксат сурап жатат',
  _K.allow: 'Уруксат берүү',
  _K.deny: 'Тыюу салуу',
  _K.passwordChangeTitle: 'Жаңы сырсөз ойлоп табыңыз',
  _K.passwordChangeBody:
      'Сырсөзүңүз убактылуу болчу. Улантуу үчүн өзүңүздүкүн коюңуз.',
  _K.save: 'Сактоо',
  _K.refusedTitle: 'Кирүү аткарылган жок',
  _K.refusedBody: 'Кирүү аягына чыккан жок.',
  _K.tryAgain: 'Кайра аракет кылуу',
  _K.closedTitle: 'Кирүү жабык',
  _K.closedBody: 'Азыр кирүүгө болбойт.',
  _K.failedTitle: 'Кирүү мүмкүн болбоду',
  _K.waiting: 'Ырастоо күтүлүүдө…',
  _K.cancel: 'Жокко чыгаруу',
  _K.invalidCredentials: 'Почта же сырсөз туура эмес.',
  _K.codeInvalid: 'Код туура эмес. Текшерип, кайра аракет кылыңыз.',
  _K.codeExpired: 'Бул код мындан ары жарабайт. Жаңысын сураңыз.',
  _K.throttled: 'Аракеттер өтө көп. Бир аз күтүп, кайра аракет кылыңыз.',
  _K.throttledFor: 'Аракеттер өтө көп. {seconds} сек. кийин кайталаңыз.',
  _K.passwordNotOffered: 'Сырсөз менен кирүү жеткиликсиз.',
  _K.nativeSignInOff: 'Колдонмодон кирүү өчүрүлгөн.',
  _K.attestationFailed: 'Бул түзмөктө колдонмону текшерүү мүмкүн болбоду. Аны дүкөндөн жаңыртыңыз.',
  _K.requestExpired: 'Кирүү өтө көп убакыт алды, ошондуктан кайра башталды.',
  _K.sessionEnded: 'Сеанс аяктады. Кайра кириңиз.',
  _K.passwordTooShort: 'Кеминде {min} белги колдонуңуз.',
  _K.passwordBreached:
      'Бул сырсөз маалымат агып кетүүлөрдө кездешкен. Башкасын тандаңыз.',
  _K.passwordRejected: 'Бул сырсөздү колдонууга болбойт. Башкасын тандаңыз.',
  _K.resetInvalid: 'Сырсөздү алмаштыруунун мөөнөтү бүттү. Кайра кириңиз.',
  _K.registrationClosed: 'Бул жерде жаңы аккаунт түзүүгө болбойт.',
  _K.emailTaken:
      'Бул даректи жаңы аккаунт үчүн колдонууга болбойт. Кирип көрүңүз.',
  _K.termsRequired: 'Аккаунт түзүү үчүн шарттарды кабыл алыңыз.',
  _K.accountBlocked: 'Аккаунт бөгөттөлгөн.',
  _K.phoneInvalid: 'Телефон номери туура эмес.',
  _K.phoneCountry: 'Бул өлкөнүн номерлери менен кирүүгө болбойт.',
  _K.phoneUndeliverable:
      'Кодду жөнөтүү мүмкүн болбоду. Башка жол менен аракет кылыңыз.',
  _K.passkeyFailed: 'Кирүү ачкычын колдонуу мүмкүн болбоду.',
  _K.providerAppFailed: 'Бул түзмөктө бул провайдер аркылуу кирүү мүмкүн болгон жок. Кайра аракет кылыңыз же башка жолду тандаңыз.',
  _K.network:
      'Сервер менен байланыш жок. Интернетти текшерип, кайра аракет кылыңыз.',
  _K.server: 'Сервер жооп берген жок. Кийинчерээк аракет кылыңыз.',
  _K.unexpected: 'Кирүүдө ката кетти. Кайра баштаңыз.',
  _K.unknown: 'Кирүү уланбай калды ({code}).',
};
