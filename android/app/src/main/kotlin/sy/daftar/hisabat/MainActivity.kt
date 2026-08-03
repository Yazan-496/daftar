package sy.daftar.hisabat

import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /**
     * Which handset this is, for the panel's device list.
     *
     * ANDROID_ID is unique per app-signing-key, per user, per device, and — the
     * property that matters here — it survives the app being uninstalled and
     * installed again. The subscription number does not: it lives in the ledger
     * database, so a reinstall generates a new one and the panel would show one
     * more "user" every time somebody reinstalled.
     *
     * This does NOT bind the licence. Activation is still signed over the
     * subscription number so a paying customer can change phones by restoring a
     * backup. This is only ever used to recognise a row that already exists.
     *
     * Nothing here identifies a person: no accounts, no phone number, no IMEI.
     * ANDROID_ID is scoped to this app's signing key, so it cannot be matched
     * against any other app's records.
     */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sy.daftar.hisabat/device",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> result.success(
                    mapOf(
                        "id" to Settings.Secure.getString(
                            contentResolver,
                            Settings.Secure.ANDROID_ID,
                        ),
                        // "HUAWEI JKM-LX1" reads better in a list than a model
                        // code alone, and tells you what you are supporting.
                        "name" to "${Build.MANUFACTURER} ${Build.MODEL}".trim(),
                    ),
                )
                else -> result.notImplemented()
            }
        }
    }
}
