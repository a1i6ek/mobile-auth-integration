import CryptoKit
import DeviceCheck
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Attestation") {
      AppAttest.register(with: registrar.messenger())
    }
  }
}

/// App Attest for the identity server's app attestation: a key in the Secure Enclave, attested
/// once over the SHA-256 of a challenge, then an assertion over each new challenge. The Dart side
/// keeps the key ID (in the Keychain) and decides which to ask for.
enum AppAttest {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.avtotet.store/attestation", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let service = DCAppAttestService.shared
      guard call.method == "appAttest" else { return result(FlutterMethodNotImplemented) }
      guard service.isSupported else {
        return result(FlutterError(code: "unavailable", message: "App Attest is not supported here", details: nil))
      }
      guard let args = call.arguments as? [String: Any], let challenge = args["challenge"] as? String else {
        return result(FlutterError(code: "bad_request", message: "no challenge", details: nil))
      }
      let hash = Data(SHA256.hash(data: Data(challenge.utf8)))
      let fail = { (error: Error) in
        result(FlutterError(code: "unavailable", message: error.localizedDescription, details: nil))
      }

      if let keyID = args["keyId"] as? String {
        service.generateAssertion(keyID, clientDataHash: hash) { assertion, error in
          DispatchQueue.main.async {
            if let assertion { result(["keyId": keyID, "assertion": assertion.base64EncodedString()]) }
            else { fail(error!) }
          }
        }
        return
      }
      service.generateKey { keyID, error in
        guard let keyID else { return DispatchQueue.main.async { fail(error!) } }
        service.attestKey(keyID, clientDataHash: hash) { attestation, error in
          DispatchQueue.main.async {
            if let attestation { result(["keyId": keyID, "attestation": attestation.base64EncodedString()]) }
            else { fail(error!) }
          }
        }
      }
    }
  }
}
