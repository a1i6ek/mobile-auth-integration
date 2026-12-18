import java.net.URI
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The app's own sign-in settings (../config/FORMAT.md), the same file the Dart side loads:
// AUTH_CONFIG from --dart-define, else config/auth.json.
val authConfigPath: String = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.map { String(Base64.getDecoder().decode(it)) }
    ?.firstOrNull { it.startsWith("AUTH_CONFIG=") }
    ?.substringAfter("=")
    ?: "config/auth.json"
val authConfigFile = rootProject.file("../$authConfigPath")

@Suppress("UNCHECKED_CAST")
val authConfig = groovy.json.JsonSlurper().parse(authConfigFile) as Map<String, Any?>
val authRedirectScheme = URI(
    (authConfig["redirect_uri"] as String?) ?: error("$authConfigFile: redirect_uri is required"),
).scheme
// Each provider's App Link for Android (Telegram's, from @BotFather): only this app receives it.
@Suppress("UNCHECKED_CAST")
val providerAppLinks = (authConfig["providers"] as Map<String, Map<String, Any?>>? ?: emptyMap())
    .values
    .mapNotNull { (it["android_app_link"] as String?)?.takeIf(String::isNotEmpty) }
    .map { URI(it) }
    .onEach { require(it.scheme == "https") { "$authConfigFile: App Links are https: $it" } }
// The manifest needs a value; a host that is never served when no provider has one.
val providerAppLink = providerAppLinks.firstOrNull() ?: URI("https://no-provider-app.invalid/none")

android {
    namespace = "com.avtotet.store"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.avtotet.store"
        // Android 6+: the Keystore that flutter_secure_storage keeps the refresh token in.
        // google_sign_in_android needs 24.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        manifestPlaceholders["authRedirectScheme"] = authRedirectScheme
        manifestPlaceholders["providerAppLinkHost"] = providerAppLink.host
        manifestPlaceholders["providerAppLinkPath"] = providerAppLink.path.ifEmpty { "/" }
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The release key from android/key.properties (never committed): storeFile, storePassword,
    // keyAlias, keyPassword. Without it a release build is signed with the debug key, for
    // `flutter run --release` only; Play refuses it, and Telegram's App Link knows only the
    // certificates registered in @BotFather.
    val keyProperties = rootProject.file("key.properties").takeIf { it.exists() }?.let { file ->
        Properties().apply { file.inputStream().use(::load) }
    }
    signingConfigs {
        if (keyProperties != null) {
            create("release") {
                storeFile = rootProject.file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // The debug key lets `flutter run --release` work on a machine without the upload
            // key; a bundle for the store is refused without it, below.
            signingConfig = signingConfigs.getByName(if (keyProperties != null) "release" else "debug")
        }
    }
}

// A store bundle signed with the debug key would be another app to Play, App Links and
// Credential Manager: android/key.properties (with the upload key) is required for one.
gradle.taskGraph.whenReady {
    if (rootProject.file("key.properties").exists().not() &&
        allTasks.any { it.path == ":app:bundleRelease" }
    ) {
        throw GradleException("android/key.properties is missing: a release bundle is signed with the upload key")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Play Integrity (classic requests): proves each native sign-in comes from this app, as
    // published, on a real device (the identity server's "App attestation").
    implementation("com.google.android.play:integrity:1.4.0")
}
