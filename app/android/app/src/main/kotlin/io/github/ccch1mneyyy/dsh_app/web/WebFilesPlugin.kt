package io.github.ccch1mneyyy.dsh_app.web

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.webkit.CookieManager
import android.webkit.MimeTypeMap
import android.webkit.WebView
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import io.github.ccch1mneyyy.dsh_app.MainActivity
import io.github.ccch1mneyyy.dsh_app.R
import io.github.ccch1mneyyy.dsh_app.i18n.AppStrings
import java.io.File
import kotlin.concurrent.thread

/**
 * File picking for embedded WebViews:
 * - "pick" / "cancel": strict system-selected content URIs (no persistent grant or cache copy).
 * - "searchLocalFiles" / "getUriForPath": background local search for Gemini Web's accessible picker.
 * - "configureGeminiWeb" / "flushCookies": Chrome-like UA and persistent third-party cookies.
 */
class WebFilesPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {
    private data class Pending(
        val owner: String,
        val view: WebView,
        val url: String,
        val multiple: Boolean,
        val useChooser: Boolean,
        val result: MethodChannel.Result,
    )

    private data class FoundFile(
        val file: File,
        val canonicalPath: String,
        val parentName: String,
        val sizeBytes: Long,
        val modifiedMs: Long,
    )

    private var engine: FlutterPlugin.FlutterPluginBinding? = null
    private var activity: ActivityPluginBinding? = null
    private var channel: MethodChannel? = null
    private var pending: Pending? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    // Cancelling the owner does not dismiss the system picker. Do not let a
    // late result satisfy a new request with the same Activity request code.
    private var waiting = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        engine = binding
        channel = MethodChannel(binding.binaryMessenger, "dsh/web-files").also { it.setMethodCallHandler(this) }
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        cancel()
        channel?.setMethodCallHandler(null)
        channel = null
        engine = null
    }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addActivityResultListener(this)
    }
    override fun onDetachedFromActivityForConfigChanges() {
        cancel()
        activity?.removeActivityResultListener(this)
        activity = null
    }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        waiting = false
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(call, result, useChooser = false)
            "pickChooser" -> pick(call, result, useChooser = true)
            "cancel" -> {
                if (call.argument<String>("owner") == pending?.owner) cancel()
                result.success(null)
            }
            "searchLocalFiles" -> searchLocalFiles(call, result)
            "getUriForPath" -> getUriForPath(call, result)
            "configureGeminiWeb" -> configureGeminiWeb(call, result)
            "flushCookies" -> flushCookies(result)
            else -> result.notImplemented()
        }
    }

    private fun configureGeminiWeb(call: MethodCall, result: MethodChannel.Result) {
        val binding = engine
        val id = (call.argument<Any>("webViewId") as? Number)?.toLong()
        val view = if (binding != null && id != null) {
            runCatching { WebViewFlutterAndroidExternalApi.getWebView(binding, id) }.getOrNull()
        } else {
            null
        }
        if (view == null) {
            result.success(null)
            return
        }
        val settings = view.settings
        val cleanUa = WebFilePolicy.sanitizeChromeUserAgent(settings.userAgentString)
        settings.userAgentString = cleanUa
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = true
        settings.allowContentAccess = true
        val cookies = CookieManager.getInstance()
        cookies.setAcceptCookie(true)
        cookies.setAcceptThirdPartyCookies(view, true)
        result.success(cleanUa)
    }

    private fun flushCookies(result: MethodChannel.Result) {
        runCatching { CookieManager.getInstance().flush() }
        result.success(true)
    }

    private fun getUriForPath(call: MethodCall, result: MethodChannel.Result) {
        val context = engine?.applicationContext
        val rawPath = call.argument<String>("path")?.trim().orEmpty()
        if (context == null || rawPath.isEmpty()) {
            result.success(null)
            return
        }
        thread(name = "dsh-web-file-uri", isDaemon = true) {
            val uri = runCatching {
                val file = File(rawPath)
                if (!file.isFile || !file.canRead()) return@runCatching null
                val canonical = file.canonicalPath
                val dataDir = context.applicationInfo.dataDir?.let { runCatching { File(it).canonicalPath }.getOrNull() }
                val allowedArtifactsDir = runCatching { File(context.cacheDir, "artifacts").canonicalPath }.getOrNull()
                val allowedShareDir = runCatching { File(context.cacheDir, "share").canonicalPath }.getOrNull()
                val inAllowedCache =
                    (allowedArtifactsDir != null && canonical.startsWith("$allowedArtifactsDir/")) ||
                        (allowedShareDir != null && canonical.startsWith("$allowedShareDir/"))
                if (!inAllowedCache && WebFilePolicy.isPrivateAppPath(canonical, dataDir)) return@runCatching null
                resolveShareableUri(context, file)
            }.getOrNull()
            mainHandler.post { result.success(uri) }
        }
    }

    private fun searchLocalFiles(call: MethodCall, result: MethodChannel.Result) {
        val context = engine?.applicationContext
        if (context == null) {
            result.success(mapOf("hasPermission" to false, "files" to emptyList<Map<String, Any>>()))
            return
        }
        val query = call.argument<String>("query")?.trim().orEmpty()
        val category = call.argument<String>("category")?.trim().orEmpty().ifEmpty { "recent" }
        val limit = ((call.argument<Any>("limit") as? Number)?.toInt() ?: DEFAULT_LIMIT).coerceIn(1, MAX_LIMIT)
        val hasPermission = hasStoragePermission(context)

        thread(name = "dsh-web-file-search", isDaemon = true) {
            val payload = runCatching {
                val files = scanLocalFiles(context, query, category, limit)
                val items = files.mapNotNull { entry ->
                    val uri = resolveShareableUri(context, entry.file) ?: return@mapNotNull null
                    mapOf<String, Any>(
                        "name" to entry.file.name,
                        "path" to entry.canonicalPath,
                        "uri" to uri,
                        "parentName" to entry.parentName,
                        "sizeBytes" to entry.sizeBytes,
                        "modifiedMs" to entry.modifiedMs,
                    )
                }
                mapOf("hasPermission" to hasPermission, "files" to items)
            }.getOrElse {
                mapOf("hasPermission" to hasPermission, "files" to emptyList<Map<String, Any>>())
            }
            mainHandler.post { result.success(payload) }
        }
    }

    private fun scanLocalFiles(
        context: Context,
        query: String,
        category: String,
        limit: Int,
    ): List<FoundFile> {
        val dataDir = context.applicationInfo.dataDir?.let { runCatching { File(it).canonicalPath }.getOrNull() }
        val results = ArrayList<FoundFile>(limit * 2)
        val seenFiles = HashSet<String>()
        val visitedDirs = HashSet<String>()
        var visitedEntries = 0

        fun record(file: File) {
            if (!file.isFile || !file.canRead()) return
            val canonical = runCatching { file.canonicalPath }.getOrNull() ?: return
            if (WebFilePolicy.isPrivateAppPath(canonical, dataDir)) return
            if (!seenFiles.add(canonical)) return
            val parent = file.parentFile
            val parentName = WebFilePolicy.friendlyParentName(parent?.name, parent?.parentFile?.name)
            results.add(
                FoundFile(
                    file = file,
                    canonicalPath = canonical,
                    parentName = parentName,
                    sizeBytes = file.length(),
                    modifiedMs = file.lastModified(),
                ),
            )
        }

        // Direct path pasted into the search box (e.g. /sdcard/Download/report.zip).
        WebFilePolicy.normalizeDirectPathQuery(query)?.let { directPath ->
            val direct = File(directPath)
            if (direct.isFile && direct.canRead()) {
                record(direct)
            } else if (direct.isDirectory && direct.canRead()) {
                val children = runCatching { direct.listFiles() }.getOrNull().orEmpty()
                for (child in children) {
                    if (++visitedEntries > MAX_VISITED_ENTRIES) break
                    if (child.isFile && WebFilePolicy.matchesSearchCategory(child.name, category)) {
                        record(child)
                    }
                }
            }
        }

        val storageRoot = externalStorageRoot()
        val hasQuery = query.isNotEmpty()
        val roots = WebFilePolicy.searchRelativeRoots(category, hasQuery)

        fun walk(dir: File, depth: Int) {
            if (depth > MAX_DEPTH || visitedEntries >= MAX_VISITED_ENTRIES) return
            if (!dir.isDirectory || !dir.canRead()) return
            val canonicalDir = runCatching { dir.canonicalPath }.getOrNull() ?: return
            if (WebFilePolicy.isPrivateAppPath(canonicalDir, dataDir)) return
            if (!visitedDirs.add(canonicalDir)) return
            val children = runCatching { dir.listFiles() }.getOrNull() ?: return
            for (child in children) {
                if (++visitedEntries > MAX_VISITED_ENTRIES) return
                val name = child.name
                if (name.isEmpty()) continue
                if (child.isDirectory) {
                    // Skip hidden system/cache folders unless scanning WhatsApp/Telegram media explicitly.
                    if (name.startsWith('.')) continue
                    walk(child, depth + 1)
                } else if (child.isFile) {
                    if (!WebFilePolicy.matchesSearchCategory(name, if (hasQuery) "all" else category)) continue
                    val fullPath = child.absolutePath
                    if (!WebFilePolicy.matchesSearchQuery(name, fullPath, query)) continue
                    record(child)
                }
            }
        }

        for (rel in roots) {
            if (visitedEntries >= MAX_VISITED_ENTRIES) break
            walk(File(storageRoot, rel), 0)
        }

        results.sortByDescending { it.modifiedMs }
        return if (results.size > limit) results.subList(0, limit) else results
    }

    private fun externalStorageRoot(): File {
        @Suppress("DEPRECATION")
        val env = runCatching { Environment.getExternalStorageDirectory() }.getOrNull()
        return if (env != null && env.exists()) env else File("/sdcard")
    }

    private fun hasStoragePermission(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            context.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }
    }

    private fun resolveShareableUri(context: Context, file: File): String? {
        val authority = "${context.packageName}.files"
        return runCatching {
            FileProvider.getUriForFile(context, authority, file).toString()
        }.getOrElse {
            runCatching { Uri.fromFile(file).toString() }.getOrNull()
        }
    }

    private fun pick(call: MethodCall, result: MethodChannel.Result, useChooser: Boolean) {
        val binding = engine
        val activity = activity?.activity
        val id = (call.argument<Any>("webViewId") as? Number)?.toLong()
        val view = if (binding != null && id != null) {
            runCatching { WebViewFlutterAndroidExternalApi.getWebView(binding, id) }.getOrNull()
        } else {
            null
        }
        val owner = call.argument<String>("owner")
        val url = call.argument<String>("url")
        if (waiting || pending != null || activity == null || !MainActivity.inForeground ||
            view == null || !view.isShown || owner.isNullOrEmpty() || url.isNullOrEmpty() || view.url != url
        ) {
            result.success(emptyList<String>())
            return
        }
        val multiple = call.argument<Boolean>("multiple") == true
        val launchIntent = if (useChooser) {
            val base = Intent(Intent.ACTION_GET_CONTENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val title = runCatching { AppStrings.get(activity, R.string.gemini_file_chooser_title) }.getOrNull()
            Intent.createChooser(base, title)
        } else {
            val types = WebFilePolicy.acceptTypes(call.argument<List<String>>("acceptTypes") ?: emptyList()) {
                MimeTypeMap.getSingleton().getMimeTypeFromExtension(it)
            }
            Intent(Intent.ACTION_GET_CONTENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = types.singleOrNull() ?: "*/*"
                if (types.size > 1) putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
        pending = Pending(owner, view, url, multiple, useChooser, result)
        waiting = true
        try {
            activity.startActivityForResult(launchIntent, REQUEST)
        } catch (_: Exception) {
            waiting = false
            cancel()
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        waiting = false
        val request = pending ?: return true
        pending = null
        val context = engine?.applicationContext
        if (resultCode != Activity.RESULT_OK || data == null || context == null ||
            request.view.url != request.url || !request.view.isAttachedToWindow
        ) {
            request.result.success(emptyList<String>())
            return true
        }
        val uris = data.clipData?.let { clip -> (0 until clip.itemCount).map { clip.getItemAt(it).uri } }
            ?: listOfNotNull(data.data)
        val dataDir = context.applicationInfo.dataDir?.let { runCatching { File(it).canonicalPath }.getOrNull() }
        val allowed = uris.isNotEmpty() && (request.multiple || uris.size == 1) && uris.all { uri ->
            if (uri == null) return@all false
            if (request.useChooser) {
                when (uri.scheme?.lowercase()) {
                    "content" -> !uri.authority.isNullOrEmpty() &&
                        WebFilePolicy.isExternalContent(uri.toString(), context.packageName) &&
                        context.packageManager.resolveContentProvider(uri.authority ?: "", 0)?.applicationInfo?.uid !=
                            Process.myUid() &&
                        context.checkUriPermission(
                            uri,
                            Process.myPid(),
                            Process.myUid(),
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        ) == PackageManager.PERMISSION_GRANTED
                    "file" -> {
                        val path = uri.path ?: return@all false
                        val canonical = runCatching { File(path).canonicalPath }.getOrNull() ?: return@all false
                        !WebFilePolicy.isPrivateAppPath(canonical, dataDir)
                    }
                    else -> false
                }
            } else {
                WebFilePolicy.isExternalContent(uri.toString(), context.packageName) &&
                    context.packageManager.resolveContentProvider(uri.authority ?: "", 0)?.applicationInfo?.uid !=
                        Process.myUid() &&
                    context.checkUriPermission(
                        uri,
                        Process.myPid(),
                        Process.myUid(),
                        Intent.FLAG_GRANT_READ_URI_PERMISSION,
                    ) == PackageManager.PERMISSION_GRANTED
            }
        }
        request.result.success(if (allowed) uris.map { it.toString() }.distinct() else emptyList<String>())
        return true
    }

    private fun cancel() {
        val request = pending
        pending = null
        request?.result?.success(emptyList<String>())
    }

    companion object {
        private const val REQUEST = 0x6D57
        private const val DEFAULT_LIMIT = 30
        private const val MAX_LIMIT = 100
        private const val MAX_DEPTH = 4
        private const val MAX_VISITED_ENTRIES = 8000
    }
}
