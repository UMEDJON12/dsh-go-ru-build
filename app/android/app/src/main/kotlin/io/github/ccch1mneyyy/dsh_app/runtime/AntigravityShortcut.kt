package io.github.ccch1mneyyy.dsh_app.runtime

import android.app.Activity
import android.app.AlertDialog
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import io.github.ccch1mneyyy.dsh_app.R
import io.github.ccch1mneyyy.dsh_app.i18n.AppStrings
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

/** A foreground shortcut, not a background API. The script contains neither account nor quota data. */
internal object QuotaLauncher {
    const val ACTION = "com.umedjon.dshgo.ru.action.ANTIGRAVITY_QUOTA"
    const val DIRECTORY = "Узнать лимит Gemini"
    const val LUA = """-- DSH Go RU. Открывает только экран проверки. Данные аккаунта не передаются.
require "import"
import "android.content.Intent"
local ok = pcall(function()
  local screen = Intent("com.umedjon.dshgo.ru.action.ANTIGRAVITY_QUOTA")
  screen.setClassName("com.umedjon.dshgo.ru", "io.github.ccch1mneyyy.dsh_app.MainActivity")
  screen.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
  service.startActivity(screen)
end)
if not ok then service.speak("Не удалось открыть DSH Go RU. Запустите приложение вручную.") end
return true
"""
    const val REQUEST = 59461
    const val AUTHORITY = "com.android.externalstorage.documents"
    fun allowed(folder: String): Boolean {
        val path = folder.substringAfter("primary:", "").trimEnd('/').split('/')
        if (path.size !in 2..3 || path.drop(2).any { it != DIRECTORY }) return false
        return path.first().lowercase() in setOf("解说", "jieshuo", "talkman") &&
            path[1].lowercase() in setOf("плагины", "plugins", "插件", "扩展", "extensions")
    }
}

internal class AntigravityShortcut(private val host: () -> Activity?) {
    private val main = Handler(Looper.getMainLooper())
    private val generation = AtomicLong()
    private var pending: MethodChannel.Result? = null
    val busy get() = pending != null
    private var alert: AlertDialog? = null
    private fun finish(status: String) {
        val sink = pending ?: return
        generation.incrementAndGet()
        pending = null
        alert?.dismiss()
        alert = null
        sink.success(status)
    }
    fun abandon() = finish("cancelled")
    @Suppress("DEPRECATION")
    fun choose(result: MethodChannel.Result) {
        if (busy) { result.success("busy"); return }
        val current = host() ?: run { result.success("folder"); return }
        pending = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            .putExtra(Intent.EXTRA_LOCAL_ONLY, true)
            .putExtra(DocumentsContract.EXTRA_INITIAL_URI, DocumentsContract.buildDocumentUri(
                QuotaLauncher.AUTHORITY, "primary:解说/Плагины"))
        runCatching { current.startActivityForResult(intent, QuotaLauncher.REQUEST) }
            .onFailure { finish("folder") }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != QuotaLauncher.REQUEST) return false
        val uri = data?.data
        val id = generation.get()
        val content = host()?.contentResolver
        if (!busy) return true
        if (resultCode != Activity.RESULT_OK) { finish("cancelled"); return true }
        if (content == null || uri == null || uri.scheme != "content" || uri.authority != QuotaLauncher.AUTHORITY) {
            finish("folder"); return true
        }
        fun runWrite(overwrite: Boolean, expected: ByteArray? = null) {
            thread(name = "quota-shortcut", isDaemon = true) {
                var original: ByteArray? = null
                val status = runCatching {
                    val folder = DocumentsContract.getTreeDocumentId(uri)
                    if (!QuotaLauncher.allowed(folder)) return@runCatching "folder"
                    val tree = Tree(content, uri)
                    val parent = DocumentsContract.buildDocumentUriUsingTree(uri, folder)
                    if (id != generation.get()) return@runCatching "cancelled"
                    val dir = if (folder.trimEnd('/').endsWith("/" + QuotaLauncher.DIRECTORY)) parent
                        else tree.find(parent, QuotaLauncher.DIRECTORY, true) ?: tree.create(parent, QuotaLauncher.DIRECTORY, true)
                    val file = tree.find(dir, "main.lua")
                    val output = QuotaLauncher.LUA.toByteArray()
                    if (file != null) {
                        val before = tree.read(file)
                        if (before.contentEquals(output)) return@runCatching "same"
                        if (!overwrite) {
                            original = before
                            return@runCatching "confirm"
                        }
                        if (expected == null || !before.contentEquals(expected) || id != generation.get()) return@runCatching "changed"
                        // Preserve an older backup if present rather than silently overwriting it.
                        val bak = tree.find(dir, "main.lua.bak")
                        if (bak != null) {
                            if (!tree.read(bak).contentEquals(before)) return@runCatching "backup"
                        } else tree.replace(tree.create(dir, "main.lua.bak"), before)
                        if (!tree.read(file).contentEquals(before) || id != generation.get()) return@runCatching "changed"
                        try { tree.replace(file, output) }
                        catch (e: Exception) { runCatching { tree.replace(file, before) }; throw e }
                    } else {
                        if (overwrite || id != generation.get()) return@runCatching "changed"
                        tree.replace(tree.create(dir, "main.lua"), output)
                    }
                    if (file == null) "installed" else "replaced"
                }.getOrDefault("folder")
                main.post {
                    if (!busy || id != generation.get()) return@post
                    val activity = host()
                    if (status != "confirm") finish(status)
                    else if (activity == null) finish("cancelled")
                    else runCatching {
                        alert = AlertDialog.Builder(activity)
                            .setTitle(AppStrings.get(activity, R.string.antigravity_quota_replace_title))
                            .setMessage(AppStrings.get(activity, R.string.antigravity_quota_replace_message))
                            .setPositiveButton(AppStrings.get(activity, R.string.antigravity_quota_replace_confirm)) { _, _ -> runWrite(true, original) }
                            .setNegativeButton(AppStrings.get(activity, R.string.antigravity_quota_replace_cancel)) { _, _ -> abandon() }
                            .setOnCancelListener { abandon() }
                            .show()
                    }.onFailure { finish("folder") }
                }
            }
        }
        runWrite(false)
        return true
    }

    private class Tree(val resolver: ContentResolver, val root: Uri) {
        fun find(parent: Uri, name: String, dir: Boolean = false): Uri? {
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(root, DocumentsContract.getDocumentId(parent))
            val cols = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)
            val cursor = checkNotNull(resolver.query(children, cols, null, null, null))
            var target: Uri? = null
            cursor.use {
                while (it.moveToNext()) {
                    if (it.getString(1) != name) continue
                    check(target == null && (it.getString(2) == Document.MIME_TYPE_DIR) == dir)
                    val id = it.getString(0)
                    check(id == DocumentsContract.getDocumentId(parent).trimEnd('/') + "/" + name)
                    target = DocumentsContract.buildDocumentUriUsingTree(root, id)
                }
            }
            return target
        }
        fun create(parent: Uri, name: String, dir: Boolean = false): Uri {
            val mime = if (dir) Document.MIME_TYPE_DIR else "application/octet-stream"
            val uri = checkNotNull(DocumentsContract.createDocument(resolver, parent, mime, name))
            check(uri.authority == QuotaLauncher.AUTHORITY &&
                DocumentsContract.getDocumentId(uri) == DocumentsContract.getDocumentId(parent).trimEnd('/') + "/" + name)
            return uri
        }
        fun read(uri: Uri): ByteArray {
            val out = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            checkNotNull(resolver.openInputStream(uri)).use { input ->
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    check(n > 0 && out.size() + n <= 2097152)
                    out.write(buf, 0, n)
                }
            }
            return out.toByteArray()
        }
        fun replace(uri: Uri, bytes: ByteArray) {
            checkNotNull(resolver.openOutputStream(uri, "wt")).use { it.write(bytes) }
            check(read(uri).contentEquals(bytes))
        }
    }
}
