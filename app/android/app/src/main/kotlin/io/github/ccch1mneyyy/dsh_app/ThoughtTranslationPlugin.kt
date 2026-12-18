// SPDX-License-Identifier: AGPL-3.0-only
package io.github.ccch1mneyyy.dsh_app

import android.content.Context
import io.github.ccch1mneyyy.dsh_app.mlkit.MlKitRuntime
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** All state transitions are on the main thread. Tasks do the model I/O and inference. */
internal class TranslationGate {
    private var generation = 0L
    var ready = false
        private set
    var busy = false
        private set

    // No SDK initialization on startup or a settings visit before a user
    // has ever requested the model. Never infer installation from this flag.
    fun needsSdk(action: String, requested: Boolean): Boolean =
        action != "status" || requested

    fun begin(): Long? {
        if (busy) return null
        ready = false
        busy = true
        return ++generation
    }

    fun complete(id: Long, installed: Boolean): Boolean {
        if (id != generation || !busy) return false
        ready = installed
        busy = false
        return true
    }

    fun ticket(input: String?): Long? =
        generation.takeIf { ready && !busy && !input.isNullOrBlank() && input.length <= 1024 }

    fun current(id: Long) = ready && id == generation
    fun detach() {
        ++generation
        ready = false
        busy = false
    }
}

internal class TranslationTickets private constructor(private val tickets: List<Pair<TranslationGate, Long>>) {
    fun valid() = tickets.all { (gate, ticket) -> gate.current(ticket) }

    companion object {
        fun issue(input: String?, target: TranslationGate, source: TranslationGate?): TranslationTickets? {
            val tickets = listOfNotNull(target, source).map { gate -> gate to (gate.ticket(input) ?: return null) }
            return TranslationTickets(tickets)
        }
    }
}

class ThoughtTranslationPlugin(private val app: Context) : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private val russian = TranslationGate()
    private val chinese = TranslationGate()
    private val prefs by lazy {
        app.getSharedPreferences("offline_thought", Context.MODE_PRIVATE)
    }
    private val manager by lazy {
        // DSH deliberately removes MlKitInitProvider from its manifest.
        // This shared synchronized guard also serves pairing and OCR.
        MlKitRuntime.initialize(app)
        RemoteModelManager.getInstance()
    }
    // English is ML Kit's pivot. Chinese needs its own separately requested
    // model as well as the Russian target. Never start a download on status,
    // translation, enabling the switch, opening the page or restoring a chat.
    private val ru by lazy { TranslateRemoteModel.Builder(TranslateLanguage.RUSSIAN).build() }
    private val zh by lazy { TranslateRemoteModel.Builder(TranslateLanguage.CHINESE).build() }
    private val clients = mutableMapOf<Boolean, Translator>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "com.umedjon.dshgo.ru/thought_translation")
            .also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        russian.detach()
        chinese.detach()
        release()
    }

    private fun release(chineseOnly: Boolean = false) {
        for (source in clients.keys.toList()) {
            if (!chineseOnly || source) runCatching { clients.remove(source)?.close() }
        }
    }

    private fun failure(result: MethodChannel.Result) {
        // No exception messages or snapshots of text in logs or returned errors.
        if (channel != null) result.error("unavailable", "Offline translation unavailable", null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status", "download", "delete" -> model(call.method, false, result)
            "statusZh", "downloadZh", "deleteZh" -> model(call.method.removeSuffix("Zh"), true, result)
            "translate", "translateZh" -> translate(call.arguments as? String, call.method == "translateZh", result)
            "release" -> {
                release()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun model(action: String, fromChinese: Boolean, result: MethodChannel.Result) {
        val gate = if (fromChinese) chinese else russian
        val requested = if (fromChinese) "requested_zh_ru" else "requested_en_ru"
        val lang = if (fromChinese) TranslateLanguage.CHINESE else TranslateLanguage.RUSSIAN
        val id = gate.begin() ?: return failure(result)
        if (action == "delete") release(chineseOnly = fromChinese)
        fun failed() {
            if (gate.complete(id, false)) failure(result)
        }
        fun inspect() {
            try {
                manager.getDownloadedModels(TranslateRemoteModel::class.java).addOnCompleteListener { task ->
                    if (!task.isSuccessful) {
                        failed()
                    } else {
                        val installed = task.result.any { it.language == lang }
                        if (gate.complete(id, installed)) {
                            if (action == "delete" && !installed) {
                                runCatching { prefs.edit().remove(requested).apply() }
                            }
                            result.success(installed)
                        }
                    }
                }
            } catch (_: Exception) {
                failed()
            }
        }
        try {
            if (!gate.needsSdk(action, prefs.getBoolean(requested, false))) {
                if (gate.complete(id, false)) result.success(false)
                return
            }
            if (fromChinese && action == "download" && !russian.ready) {
                failed()
                return
            }
            if (action == "download") {
                prefs.edit().putBoolean(requested, true).apply()
            }
            when (action) {
                "download" -> manager.download(if (fromChinese) zh else ru, DownloadConditions.Builder().requireWifi().build())
                    .addOnCompleteListener { if (it.isSuccessful) inspect() else failed() }
                "delete" -> manager.deleteDownloadedModel(if (fromChinese) zh else ru)
                    .addOnCompleteListener { if (it.isSuccessful) inspect() else failed() }
                else -> inspect()
            }
        } catch (_: Exception) {
            failed()
        }
    }

    private fun translate(input: String?, fromChinese: Boolean, result: MethodChannel.Result) {
        val pair = TranslationTickets.issue(input, russian, if (fromChinese) chinese else null) ?: return failure(result)
        try {
            val translator = clients[fromChinese] ?: Translation.getClient(
                TranslatorOptions.Builder()
                    .setSourceLanguage(if (fromChinese) TranslateLanguage.CHINESE else TranslateLanguage.ENGLISH)
                    .setTargetLanguage(TranslateLanguage.RUSSIAN)
                    .build(),
            ).also { clients[fromChinese] = it }
            translator.translate(requireNotNull(input)).addOnCompleteListener {
                if (it.isSuccessful && pair.valid() && clients[fromChinese] === translator) {
                    result.success(it.result)
                } else {
                    failure(result)
                }
            }
        } catch (_: Exception) {
            failure(result)
        }
    }
}
