package com.avtotet.store

import android.content.Intent
import android.net.Uri
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.IntegrityTokenRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The app's native pieces:
 * - Play Integrity for the identity server's app attestation: a classic request, with the
 *   server's challenge as its nonce, so the server can decrypt and check the token itself with
 *   the Play Console's keys (a standard request only Google can).
 * - Telegram's App Link: the Telegram app sends a sign-in back to it, and it goes on to Dart.
 */
class MainActivity : FlutterActivity() {
    private var telegram: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        telegram = MethodChannel(messenger, "com.avtotet.store/telegram")
        MethodChannel(messenger, "com.avtotet.store/attestation")
            .setMethodCallHandler { call, result ->
                if (call.method != "playIntegrity") return@setMethodCallHandler result.notImplemented()
                val nonce = call.argument<String>("nonce")
                    ?: return@setMethodCallHandler result.error("bad_request", "no nonce", null)
                val builder = IntegrityTokenRequest.builder().setNonce(nonce)
                // An app not installed from Play names its Google Cloud project.
                call.argument<String>("cloudProjectNumber")?.toLongOrNull()?.let {
                    builder.setCloudProjectNumber(it)
                }
                IntegrityManagerFactory.create(applicationContext)
                    .requestIntegrityToken(builder.build())
                    .addOnSuccessListener { result.success(it.token()) }
                    .addOnFailureListener { result.error("unavailable", it.message, null) }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        providerAppLink(intent.data)?.let { telegram?.invokeMethod("callback", it.toString()) }
    }

    /** Only an https App Link; Dart checks it is the provider's own redirect from the config. */
    private fun providerAppLink(uri: Uri?): Uri? = uri?.takeIf { it.scheme == "https" }
}
