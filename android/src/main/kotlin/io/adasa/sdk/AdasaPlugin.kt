package io.adasa.sdk

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.telephony.TelephonyManager
import android.view.WindowManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The small native part of Adasa: encodes masked frames off the UI thread,
 * gives the SDK a folder that is never backed up, and says what network and
 * time zone the phone is on.
 *
 * Masking happens in Dart before the pixels get here.
 */
class AdasaPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private lateinit var channel: MethodChannel
    private var noBackupDir: File? = null
    private var appContext: Context? = null
    private var activity: Activity? = null
    private var encoder: ExecutorService? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        noBackupDir = binding.applicationContext.noBackupFilesDir
        appContext = binding.applicationContext
        encoder = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, "io.adasa/sdk")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        appContext = null
        encoder?.shutdown()
        encoder = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "encode" -> encode(call, result)
            "storageDirectory" -> storageDirectory(result)
            "context" -> result.success(appContext?.let { phoneContext(it) })
            // Android lets a short upload finish after the app is left.
            "beginBackgroundWork", "endBackgroundWork" -> result.success(null)
            else -> result.notImplemented()
        }
    }

    private fun storageDirectory(result: MethodChannel.Result) {
        val dir = noBackupDir?.let { File(it, "adasa") }
        result.success(if (dir != null && (dir.isDirectory || dir.mkdirs())) dir.absolutePath else null)
    }

    private fun encode(call: MethodCall, result: MethodChannel.Result) {
        val rgba = call.argument<ByteArray>("rgba")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        val quality = call.argument<Int>("quality") ?: 30
        val previous = call.argument<String>("previousHash")
        val masked = call.argument<Boolean>("masked") ?: false
        if (rgba == null || width <= 0 || height <= 0 || rgba.size < width * height * 4) {
            result.error("bad_frame", "The frame's size does not match its pixels", null)
            return
        }
        // Read on the main thread, where the window lives.
        if (!masked && isScreenSecure()) {
            result.success(mapOf("secure" to true, "hash" to "", "codec" to CODEC))
            return
        }
        val executor = encoder
        if (executor == null) {
            result.error("detached", "The plugin is detached", null)
            return
        }
        executor.execute {
            val reply: Any = try {
                val hash = fnv1a64(rgba)
                if (hash == previous) {
                    mapOf("hash" to hash, "codec" to CODEC)
                } else {
                    mapOf("hash" to hash, "codec" to CODEC, "data" to webp(rgba, width, height, quality))
                }
            } catch (error: Throwable) {
                error
            }
            main.post {
                if (reply is Throwable) {
                    result.error("encode_failed", reply.message, null)
                } else {
                    result.success(reply)
                }
            }
        }
    }

    /**
     * The network, the mobile network's name and country, the time zone, and
     * the store the app came from. The SDK adds no permission for any of it:
     * the network type is read only when the app already has
     * ACCESS_NETWORK_STATE, and is left out otherwise.
     */
    private fun phoneContext(context: Context): Map<String, String?> {
        val telephony = runCatching {
            context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
        }.getOrNull()
        val country = runCatching {
            telephony?.networkCountryIso?.takeIf { it.isNotBlank() }
                ?: telephony?.simCountryIso?.takeIf { it.isNotBlank() }
        }.getOrNull()
        return mapOf(
            "network" to runCatching { network(context) }.getOrNull(),
            "carrier" to runCatching {
                telephony?.networkOperatorName?.takeIf { it.isNotBlank() }
            }.getOrNull(),
            "country" to country?.uppercase(Locale.ROOT),
            "timeZone" to runCatching { TimeZone.getDefault().id }.getOrNull(),
            "store" to runCatching { installer(context) }.getOrNull(),
        )
    }

    private fun network(context: Context): String? {
        val granted = context.checkPermission(
            Manifest.permission.ACCESS_NETWORK_STATE, Process.myPid(), Process.myUid()
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) return null
        val manager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return null
        val network = manager.activeNetwork ?: return "none"
        val capabilities = manager.getNetworkCapabilities(network) ?: return "none"
        return when {
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            else -> "other"
        }
    }

    /** The package name of the store that installed the app, if any. */
    private fun installer(context: Context): String? {
        val packages = context.packageManager
        return if (Build.VERSION.SDK_INT >= 30) {
            packages.getInstallSourceInfo(context.packageName).installingPackageName
        } else {
            @Suppress("DEPRECATION")
            packages.getInstallerPackageName(context.packageName)
        }
    }

    /** The app protects this screen from screenshots, so it is hidden whole. */
    private fun isScreenSecure(): Boolean {
        val flags = activity?.window?.attributes?.flags ?: return false
        return flags and WindowManager.LayoutParams.FLAG_SECURE != 0
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    companion object {
        private const val CODEC = "webp"

        /** [rgba] has 4 bytes per pixel, in the order Flutter's rawRgba gives. */
        fun webp(rgba: ByteArray, width: Int, height: Int, quality: Int): ByteArray {
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            try {
                // ARGB_8888 keeps its pixels as R, G, B, A bytes, premultiplied,
                // like rawRgba.
                bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba, 0, width * height * 4))
                val format = if (Build.VERSION.SDK_INT >= 30) {
                    Bitmap.CompressFormat.WEBP_LOSSY
                } else {
                    @Suppress("DEPRECATION")
                    Bitmap.CompressFormat.WEBP
                }
                val out = ByteArrayOutputStream(32 * 1024)
                bitmap.compress(format, quality.coerceIn(0, 100), out)
                return out.toByteArray()
            } finally {
                bitmap.recycle()
            }
        }

        /** 64-bit FNV-1a as 16 hex characters. The same as on iOS. */
        fun fnv1a64(bytes: ByteArray): String {
            var hash = -0x340d631b7bdddcdbL // 0xcbf29ce484222325
            for (byte in bytes) {
                hash = hash xor (byte.toLong() and 0xff)
                hash *= 0x100000001b3L
            }
            return java.lang.Long.toHexString(hash).padStart(16, '0')
        }
    }
}
