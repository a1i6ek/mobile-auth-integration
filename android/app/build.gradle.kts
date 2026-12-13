import java.net.URI
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The admin panel's exported config (../config/FORMAT.md), the same file the Dart side loads:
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
require(authConfig["format"] == "id-mobile-config" && authConfig["version"] == 1) {
    "$authConfigFile is not an id-mobile-config version 1 file"
}
val authApplication = authConfig["application"] as Map<String, Any?>
val authAndroid = authConfig["android"] as Map<String, Any?>? ?: emptyMap()
val authPackage = (authAndroid["package"] as String?).orEmpty()
    .ifEmpty { error("$authConfigFile: android.package is required") }
val authRedirectScheme = URI(authApplication["redirect_uri"] as String).scheme
// Each offered provider's app link (Telegram's from @BotFather): only this app receives it. The
// export leaves it empty, as the server keeps none; config/provider_apps.json is the app's own.
@Suppress("UNCHECKED_CAST")
val providerApps = rootProject.file("../config/provider_apps.json")
    .takeIf { it.exists() }
    ?.let { groovy.json.JsonSlurper().parse(it) as Map<String, Map<String, Any?>> }
    ?: emptyMap()
val providerAppLinks = (authConfig["social"] as List<Map<String, Any?>>? ?: emptyList())
    .mapNotNull { provider ->
        (provider["android_redirect_uri"] as String?)?.takeIf(String::isNotEmpty)
            ?: (providerApps[provider["slug"]]?.get("android_redirect_uri") as String?)
                ?.takeIf(String::isNotEmpty)
    }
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
        applicationId = authPackage
        // Android 6+: the Keystore that flutter_secure_storage keeps the refresh token in.
        minSdk = maxOf(flutter.minSdkVersion, 23)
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
            signingConfig = signingConfigs.getByName(if (keyProperties != null) "release" else "debug")
        }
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
