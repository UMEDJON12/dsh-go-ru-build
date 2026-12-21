package io.github.ccch1mneyyy.dsh_app.runtime

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import org.json.JSONObject
import java.io.File
import java.io.OutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

/** One local operation at a time. None of these methods is registered with the Remote API. */
class AntigravityPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {
    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private val main = Handler(Looper.getMainLooper())
    private var bound: ActivityPluginBinding? = null
    private val host get() = bound?.activity?.takeUnless { it.isFinishing || it.isDestroyed }
    private val shortcut = AntigravityShortcut { host }
    @Volatile private var current: Session? = null
    private val wire = AntigravityProtocol

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "dsh/antigravity")
        methods.setMethodCallHandler(this)
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        current?.stop("cancelled")
        current = null
        shortcut.abandon()
    }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        bound = binding
        binding.addActivityResultListener(this)
    }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() {
        bound?.removeActivityResultListener(this)
        bound = null
    }
    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        shortcut.abandon()
        current?.stop("cancelled")
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) =
        shortcut.onActivityResult(requestCode, resultCode, data)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong()
        val active = current?.takeIf { it.id == id }
        when (call.method) {
            "run" -> {
                val action = call.argument<String>("action")
                when {
                    action == null || action !in wire.actions || id == null -> result.success(wire.error("failed"))
                    current != null || shortcut.busy -> result.success(mapOf("error" to "busy"))
                    host == null -> result.success(wire.error("engine"))
                    else -> {
                        val lease = RuntimeController.get(context).captureCliLease()
                        if (lease == null) result.success(wire.error("engine"))
                        else {
                            val request = if (action == "orchestratorPost") JSONObject()
                                .put("planner", call.argument<String>("planner"))
                                .put("executor", call.argument<String>("executor")) else null
                            val next = Session(id, action, lease, result, request)
                            current = next
                            next.start()
                        }
                    }
                }
            }
            "cancel" -> {
                active?.stop("cancelled")
                result.success(active != null)
            }
            "reopen" -> result.success(active?.reopen() == true)
            "answer" -> result.success(active?.submit(call.argument<String>("value")) == true)
            "shortcut" -> {
                if (current != null) result.success("busy") else shortcut.choose(result)
            }
            else -> result.notImplemented()
        }
    }

    private inner class Session(
        val id: Long,
        val action: String,
        val lease: RuntimeController.CliLease,
        val callback: MethodChannel.Result,
        val request: JSONObject?,
    ) {
        @Volatile private var child: Process? = null
        @Volatile private var pendingUrl: String? = null
        @Volatile private var acceptsAnswer = false
        private val stopped = AtomicReference<String?>()
        private val deadline = SystemClock.elapsedRealtime() + when (action) {
            "status" -> 60000L
            "disconnect", "quota", "orchestratorGet", "orchestratorPost" -> 140000L
            else -> 720000L
        }
        private fun valid() = current === this && stopped.get() == null && lease.current()
        private val watcher = object : Runnable {
            override fun run() {
                if (current !== this@Session) return
                if (!lease.current()) stop("engine")
                else if (SystemClock.elapsedRealtime() >= deadline) stop("timeout")
                else if (stopped.get() == null) main.postDelayed(this, 750L)
            }
        }
        fun start() {
            main.postDelayed(watcher, 750L)
            thread(name = "agy-dialog", isDaemon = true) {
                val outcome = runCatching { converse() }.getOrElse { wire.error("failed") }
                pendingUrl = null
                acceptsAnswer = false
                val process = child
                runCatching { process?.outputStream?.close() }
                runCatching {
                    if (process != null && !process.waitFor(1400, TimeUnit.MILLISECONDS)) process.destroyForcibly()
                }
                child = null
                main.post {
                    main.removeCallbacks(watcher)
                    if (current === this) {
                        current = null
                        val cancelled = stopped.get() ?: if (!lease.current()) "engine" else null
                        callback.success(if (cancelled == null) outcome else wire.error(cancelled))
                    }
                }
            }
        }

        private fun send(output: OutputStream, command: JSONObject) {
            synchronized(output) {
                output.write((command.toString() + "\n").toByteArray(Charsets.UTF_8))
                output.flush()
            }
        }
        fun stop(reason: String) {
            if (!stopped.compareAndSet(null, reason)) return
            pendingUrl = null
            acceptsAnswer = false
            val process = child ?: return
            thread(name = "agy-stop", isDaemon = true) {
                runCatching { send(process.outputStream, JSONObject().put("kind", "cancel")) }
                runCatching { process.outputStream.close() }
            }
            main.postDelayed({
                if (child === process) runCatching { process.destroyForcibly() }
            }, 1800L)
        }
        fun submit(answer: String?): Boolean {
            val process = child ?: return false
            if (answer == null || answer.length !in 1..8192 || !valid() || !acceptsAnswer) return false
            acceptsAnswer = false
            thread(name = "agy-answer", isDaemon = true) {
                if (valid()) runCatching {
                    send(process.outputStream, JSONObject().put("kind", "answer").put("value", answer))
                }.onFailure { stop("failed") }
            }
            return true
        }
        private fun browse(activity: Activity, url: String): Boolean = runCatching {
            // The user signs in only in a browser. No WebView, implicit callback receiver or return extras.
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE)
            activity.startActivity(intent)
            true
        }.getOrDefault(false)
        fun reopen(): Boolean {
            val url = pendingUrl ?: return false
            val activity = host ?: return false
            return valid() && browse(activity, url)
        }
        private fun launch(url: String): Boolean {
            if (pendingUrl != null || !valid()) return false
            val latch = CountDownLatch(1)
            var opened = false
            main.post {
                try {
                    val activity = host
                    if (valid() && activity != null && activity.hasWindowFocus()) {
                        pendingUrl = url
                        opened = browse(activity, url)
                    }
                } finally { latch.countDown() }
            }
            return latch.await(8, TimeUnit.SECONDS) && opened
        }
        private fun onPhase(phase: String) {
            if (phase == "verifying") pendingUrl = null
            acceptsAnswer = phase == "manual" || phase == "invalid"
            main.post { if (valid()) methods.invokeMethod("phase", mapOf("id" to id, "phase" to phase)) }
        }

        private fun converse(): Map<String, Any> {
            if (!valid()) return wire.error("engine")
            val process = DshProcess.startAntigravity(context, lease, action, ::valid)
                ?: return wire.error("cancelled")
            child = process
            if (!valid()) { process.destroyForcibly(); return wire.error("cancelled") }
            request?.let { send(process.outputStream, it) }
            process.inputStream.bufferedReader(Charsets.UTF_8).use { reader ->
                while (valid()) {
                    val line = wire.readFrame(reader) ?: break
                    val finished = wire.consume(line, action, ::launch, ::onPhase)
                    if (finished != null) return finished
                }
            }
            return wire.error("unavailable")
        }
    }
}

internal object AntigravityAssets {
    val modules = listOf(
        "agy-core.mjs", "agy-fetch.mjs", "agy-control.mjs", "agy-quota.mjs", "agy-orchestrator.mjs",
        "dsh-agy-link.mjs", "agy-diagnostic.mjs", "agy-mcp.mjs", "agy-acp.mjs", "agy-adapter.mjs", "agy-profile.mjs",
    )
    fun verify(app: Context, root: File): Boolean {
        val dir = File(root, "opt/dsh-app/auth")
        return dir.canonicalFile == dir && modules.all { name ->
            val local = File(dir, name)
            local.canonicalFile == local && local.isFile && local.length() in 1..262144 &&
                app.assets.open("flutter_assets/assets/engine/auth/" + name).use { input ->
                    input.readBytes().contentEquals(local.readBytes())
                }
        }
    }
}
