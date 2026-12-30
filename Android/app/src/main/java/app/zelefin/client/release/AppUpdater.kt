package app.zelefin.client.release

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.zelefin.client.BuildConfig
import app.zelefin.client.ZelefinLog
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

/** Its own client: the shared one adds the user's access-gateway headers, which must only go to their server. */
internal val releaseHttp: OkHttpClient by lazy {
    OkHttpClient.Builder().connectTimeout(15, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS).build()
}

/** A newer build on GitHub, with the APK that suits this device. */
data class AppRelease(
    val version: String,
    val code: Int,
    val notes: String,
    val apkUrl: String,
    val apkSize: Long,
    val sha256: String,
)

object ReleaseFeed {
    private val tagPattern = Regex("""android-v(.+)-(\d+)""")
    private val apkPattern = Regex("""-(arm64-v8a|armeabi-v7a|x86_64|universal)\.apk$""")

    /** The newest published build above [currentCode] with an APK and checksum for one of [abis]. */
    fun newest(json: String, currentCode: Int, abis: List<String>): AppRelease? =
        (Json.parseToJsonElement(json) as JsonArray).mapNotNull { release(it as JsonObject, abis) }
            .filter { it.code > currentCode }
            .maxByOrNull { it.code }

    private fun release(raw: JsonObject, abis: List<String>): AppRelease? {
        if (raw.flag("draft") || raw.flag("prerelease")) return null
        val tag = tagPattern.matchEntire(raw.text("tag_name").orEmpty()) ?: return null
        val assets = (raw["assets"] as? JsonArray).orEmpty().map { it as JsonObject }.mapNotNull { asset ->
            apkPattern.find(asset.text("name").orEmpty())?.let { it.groupValues[1] to asset }
        }.toMap()
        val asset = (abis + "universal").firstNotNullOfOrNull { assets[it] } ?: return null
        // Without a checksum the download can't be checked, so the release isn't offered.
        val digest = asset.text("digest")?.takeIf { it.startsWith("sha256:") }?.removePrefix("sha256:") ?: return null
        val url = asset.text("browser_download_url")?.takeIf { it.startsWith("https://github.com/") } ?: return null
        return AppRelease(
            version = tag.groupValues[1],
            code = tag.groupValues[2].toIntOrNull() ?: return null,
            notes = plainNotes(raw.text("body").orEmpty()),
            apkUrl = url,
            apkSize = asset["size"]?.jsonPrimitive?.longOrNull ?: 0,
            sha256 = digest.lowercase(),
        )
    }

    /** Release notes are light Markdown; the dialog shows them as plain text. */
    internal fun plainNotes(markdown: String): String = markdown.replace("\r", "")
        .replace(Regex("""\[([^\]]+)]\([^)]+\)"""), "$1")
        .replace("**", "").replace("`", "")
        .lines().joinToString("\n") { it.replace(Regex("^#+ *"), "").replace(Regex("^( *)[-*] "), "$1• ") }
        .replace(Regex("\n{3,}"), "\n\n").trim()

    private fun JsonObject.text(key: String) = this[key]?.jsonPrimitive?.contentOrNull
    private fun JsonObject.flag(key: String) = this[key]?.jsonPrimitive?.booleanOrNull == true
}

/** Checks GitHub for a newer build, downloads it, checks it, and hands it to Android's installer. */
object AppUpdater {
    sealed interface Phase {
        data object Idle : Phase
        data object Checking : Phase
        data object UpToDate : Phase
        data class Available(val release: AppRelease) : Phase
        data class Downloading(val release: AppRelease, val fraction: Float) : Phase
        /** Downloaded and checked. Android may still need permission to install from Zelefin. */
        data class Ready(val release: AppRelease, val file: File) : Phase
        data class Installing(val release: AppRelease) : Phase
        data class Failed(val message: String, val release: AppRelease?) : Phase
    }

    private const val FEED = "https://api.github.com/repos/rndllb/Zelefin/releases?per_page=20"
    private const val LAST_CHECK = "lastCheck"
    private const val SKIPPED = "skippedCode"
    private const val AUTOMATIC = "automatic"
    private const val WAITING = "waitingForPermission"
    private const val DAY = 24 * 60 * 60 * 1000L

    var phase by mutableStateOf<Phase>(Phase.Idle)
        internal set

    /** The pop-up is up. Settings can show the same state without it. */
    var prompting by mutableStateOf(false)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var job: Job? = null

    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences("zelefin.updates", Context.MODE_PRIVATE)

    fun automatic(context: Context) = prefs(context).getBoolean(AUTOMATIC, true)
    fun setAutomatic(context: Context, on: Boolean) = prefs(context).edit().putBoolean(AUTOMATIC, on).apply()

    /** Once a day when the app opens. A test copy has another signature, so it couldn't install a release. */
    fun checkIfDue(context: Context) {
        val since = System.currentTimeMillis() - prefs(context).getLong(LAST_CHECK, 0)
        // Coming back from Android's permission page must not replace an update that is ready to install.
        if (prompting) return
        val resuming = prefs(context).contains(WAITING)
        if (BuildConfig.DEBUG || !resuming && (!automatic(context) || since in 0 until DAY)) return
        check(context, quiet = true)
    }

    fun check(context: Context, quiet: Boolean = false) {
        if (job?.isActive == true) return
        val app = context.applicationContext
        val before = phase
        phase = Phase.Checking
        job = scope.launch {
            try {
                val found = withContext(Dispatchers.IO) {
                    val request = Request.Builder().url(FEED).header("Accept", "application/vnd.github+json").header("User-Agent", "Zelefin").build()
                    releaseHttp.newCall(request).execute().use { response ->
                        if (!response.isSuccessful) throw IOException("GitHub answered ${response.code}")
                        ReleaseFeed.newest(response.body!!.string(), BuildConfig.VERSION_CODE, Build.SUPPORTED_ABIS.toList())
                    }
                }
                // With an update waiting, the next launch checks again until the user updates or taps Later.
                if (found == null || prefs(app).getInt(SKIPPED, 0) >= found.code) markChecked(app)
                if (found == null) clearDownloads(app)
                phase = found?.let(Phase::Available) ?: Phase.UpToDate
                if (found != null) prompting = !quiet || prefs(app).getInt(SKIPPED, 0) < found.code
                // Some devices restart an app when its install permission changes: pick up where the user was.
                val waiting = prefs(app).getInt(WAITING, 0)
                if (waiting != 0) prefs(app).edit().remove(WAITING).apply()
                if (found != null && waiting == found.code && mayInstall(app)) {
                    prompting = true
                    job = null
                    download(app)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                ZelefinLog.info("Updates", "Check failed: ${e.message}")
                phase = if (quiet) before else Phase.Failed("Couldn’t check for updates. Try again later.", null)
            }
        }
    }

    /** Closes the pop-up and doesn't bring it up by itself again until there is a newer build. */
    fun later(context: Context) {
        release()?.let { prefs(context).edit().putInt(SKIPPED, it.code).apply() }
        markChecked(context)
        prompting = false
        if (phase is Phase.Downloading) {
            val release = release()
            job?.cancel()
            phase = release?.let(Phase::Available) ?: Phase.Idle
        }
    }

    private fun markChecked(context: Context) = prefs(context).edit().putLong(LAST_CHECK, System.currentTimeMillis()).apply()

    fun release(): AppRelease? = when (val now = phase) {
        is Phase.Available -> now.release
        is Phase.Downloading -> now.release
        is Phase.Ready -> now.release
        is Phase.Installing -> now.release
        is Phase.Failed -> now.release
        else -> null
    }

    fun download(context: Context) {
        val release = release() ?: return
        if (job?.isActive == true) return
        val app = context.applicationContext
        phase = Phase.Downloading(release, 0f)
        job = scope.launch {
            try {
                val file = withContext(Dispatchers.IO) { fetch(app, release) }
                phase = Phase.Ready(release, file)
                install(context)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                ZelefinLog.info("Updates", "Download failed: ${e.message}")
                clearDownloads(app)
                phase = Phase.Failed("The update couldn’t be downloaded. Check your connection and try again.", release)
            }
        }
    }

    private fun ByteArray.hex() = joinToString("") { "%02x".format(it) }
    private fun folder(app: Context) = File(app.cacheDir, "updates")
    private fun clearDownloads(app: Context) { folder(app).deleteRecursively() }

    private suspend fun fetch(app: Context, release: AppRelease): File {
        val file = File(folder(app), "Zelefin-${release.code}.apk")
        val digest = MessageDigest.getInstance("SHA-256")
        // Android may restart Zelefin when the install permission changes; the finished download still counts.
        if (file.exists() && file.length() == release.apkSize) {
            file.inputStream().use { input ->
                val buffer = ByteArray(128 * 1024)
                while (true) { val read = input.read(buffer); if (read < 0) break; digest.update(buffer, 0, read) }
            }
            if (digest.digest().hex() == release.sha256) return file
        }
        clearDownloads(app)
        file.parentFile!!.mkdirs()
        val request = Request.Builder().url(release.apkUrl).header("User-Agent", "Zelefin").build()
        releaseHttp.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IOException("GitHub answered ${response.code}")
            val body = response.body!!
            val total = body.contentLength().takeIf { it > 0 } ?: release.apkSize
            body.byteStream().use { input ->
                file.outputStream().use { output ->
                    val buffer = ByteArray(128 * 1024)
                    var done = 0L
                    var shown = 0
                    while (true) {
                        kotlin.coroutines.coroutineContext.ensureActive()
                        val read = input.read(buffer)
                        if (read < 0) break
                        output.write(buffer, 0, read)
                        digest.update(buffer, 0, read)
                        done += read
                        val percent = if (total > 0) (done * 100 / total).toInt() else 0
                        if (percent != shown) {
                            shown = percent
                            withContext(Dispatchers.Main) { phase = Phase.Downloading(release, percent / 100f) }
                        }
                    }
                }
            }
        }
        if (digest.digest().hex() != release.sha256) throw IOException("Checksum doesn't match")
        val info = app.packageManager.getPackageArchiveInfo(file.path, 0) ?: throw IOException("Not an app file")
        if (info.packageName != app.packageName) throw IOException("Wrong app")
        return file
    }

    /** True once the user has let Zelefin install apps, which Android asks for on the first update. */
    fun mayInstall(context: Context) = context.packageManager.canRequestPackageInstalls()

    private var awaitingPermission = false

    /** Back from the permission page: carry on if it was allowed there. */
    fun resumeAfterPermission(context: Context) {
        if (!awaitingPermission) return
        awaitingPermission = false
        prefs(context).edit().remove(WAITING).apply()
        install(context)
    }

    fun openInstallPermission(context: Context) {
        awaitingPermission = true
        // Written at once, since Android may stop the app on the next page.
        release()?.let { prefs(context).edit().putInt(WAITING, it.code).commit() }
        val page = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
        runCatching { context.startActivity(page.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            // Some TVs have no page for a single app.
            .recoverCatching { context.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    fun install(context: Context) {
        val ready = phase as? Phase.Ready ?: return
        val app = context.applicationContext
        if (!mayInstall(app)) return
        phase = Phase.Installing(ready.release)
        job = scope.launch {
            try {
                withContext(Dispatchers.IO) { commit(app, ready.file) }
            } catch (e: Exception) {
                ZelefinLog.info("Updates", "Install failed: ${e.message}")
                phase = Phase.Failed("Android couldn’t install the update.", ready.release)
            }
        }
    }

    private fun commit(app: Context, file: File) {
        val installer = app.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(app.packageName)
        params.setSize(file.length())
        // After the first update Zelefin is its own installer, and Android can skip its second question.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            session.openWrite("zelefin", 0, file.length()).use { output ->
                file.inputStream().use { it.copyTo(output) }
                session.fsync(output)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            val reply = PendingIntent.getBroadcast(app, id, Intent(app, UpdateReceiver::class.java), flags)
            session.commit(reply.intentSender)
        }
    }

    internal fun installAnswered(context: Context, status: Int, detail: String?) {
        val release = release()
        when (status) {
            PackageInstaller.STATUS_SUCCESS -> { prompting = false; phase = Phase.UpToDate }
            // The user said no: keep the download so they can tap Install again.
            PackageInstaller.STATUS_FAILURE_ABORTED -> {
                val file = release?.let { File(folder(context), "Zelefin-${it.code}.apk") }
                phase = if (release != null && file!!.exists()) Phase.Ready(release, file) else Phase.Idle
            }
            else -> {
                ZelefinLog.info("Updates", "Install failed ($status): $detail")
                phase = Phase.Failed(
                    when (status) {
                        PackageInstaller.STATUS_FAILURE_STORAGE -> "There isn’t enough free space to install the update."
                        PackageInstaller.STATUS_FAILURE_CONFLICT -> "This copy of Zelefin was signed differently, so it can’t be updated. Install the new one from zelefin.app/android."
                        else -> "Android couldn’t install the update. You can also get it from zelefin.app/android."
                    },
                    release,
                )
            }
        }
    }
}

/** Android's answers about an install, including its request to show the confirmation. */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
            context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } else {
            AppUpdater.installAnswered(context, status, intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE))
        }
    }
}
