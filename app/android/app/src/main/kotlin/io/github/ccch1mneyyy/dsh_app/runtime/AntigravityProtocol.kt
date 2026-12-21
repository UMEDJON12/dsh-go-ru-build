package io.github.ccch1mneyyy.dsh_app.runtime

import org.json.JSONObject
import java.io.Reader
import java.net.URI
import java.net.URLDecoder

/** Strict projection, not string redaction. No untrusted message is ever sent to the Flutter UI. */
internal object AntigravityProtocol {
    val actions = setOf("status", "connect", "reconnect", "manual", "quota", "disconnect", "orchestratorGet", "orchestratorPost")
    private val phases = setOf("install", "config", "browser", "manual", "verifying", "invalid")
    private val errors = setOf(
        "failed", "catalog", "storage", "settings", "timeout", "unavailable", "network", "auth",
        "cancelled", "format", "quotaFormat", "input", "url", "unverified", "install",
        "existing", "port", "logout", "engine", "browser",
    )
    private val queryKeys = setOf(
        "access_type", "client_id", "code_challenge", "code_challenge_method", "prompt", "redirect_uri",
        "response_type", "scope", "state", "include_granted_scopes",
    )
    fun browserAddress(raw: String, manual: Boolean): Boolean = runCatching {
        require(raw.length in 1..8192 && raw.all { it.code in 33..126 && it != '\\' })
        val url = URI(raw)
        require(url.scheme == "https" && url.rawAuthority == "accounts.google.com" && url.rawFragment == null)
        require(url.rawPath in listOf("/o/oauth2/auth", "/o/oauth2/v2/auth"))
        val p = HashMap<String, String>()
        for (item in url.rawQuery.split('&')) {
            val key = item.substringBefore('=')
            val value = URLDecoder.decode(item.substringAfter('=', ""), "UTF-8")
            require(key in queryKeys && p.put(key, value) == null && value.none { it.code < 32 })
        }
        require(p["client_id"]?.endsWith(".apps.googleusercontent.com") == true)
        require(p["response_type"] == "code" && p["code_challenge_method"] == "S256")
        require(p["code_challenge"]?.matches(Regex("[A-Za-z0-9_-]{43,128}")) == true)
        require(p["state"].orEmpty().length in 1..1024)
        val redirect = p.getValue("redirect_uri")
        if (manual) require(redirect == "https://antigravity.google/oauth-callback")
        else {
            val cb = URI(redirect)
            require(cb.scheme == "http" && cb.host in listOf("127.0.0.1", "localhost") && cb.port in 1024..65535)
            require(cb.rawUserInfo == null && cb.rawPath == "/auth/callback" && cb.rawQuery == null && cb.rawFragment == null)
        }
        true
    }.getOrDefault(false)

    fun error(name: String): Map<String, Any> = mapOf("error" to (name.takeIf { it in errors } ?: "failed"))

    /** Called on a background thread. The CLI's login URL can only go to the system browser. */
    fun consume(
        line: String,
        action: String,
        launch: (String) -> Boolean,
        phase: (String) -> Unit,
    ): Map<String, Any>? {
        if (line.length > 16384) return error("format")
        val data = runCatching { JSONObject(line) }.getOrElse { return error("format") }
        if (data.opt("done") != true) {
            val kind = data.optString("phase")
            if (kind !in phases || action !in setOf("connect", "manual", "reconnect")) return error("format")
            if (kind == "manual" || kind == "browser") {
                val address = data.optString("browser")
                if (kind == "browser" && action == "manual" || !browserAddress(address, kind == "manual")) return error("url")
                if (!launch(address)) return error("browser")
            }
            phase(kind)
            return null
        }
        if (data.has("error")) return error(data.optString("error"))
        val state = data.optString("state")
        if (state !in setOf("off", "connected", "expired")) return error("format")
        if (action == "disconnect" && state != "off" || action !in setOf("status", "disconnect") && state != "connected") return error("format")
        val result = mutableMapOf<String, Any>("state" to state)
        data.optString("notice").takeIf { it in setOf("ready", "disconnected", "old") }?.let { result["notice"] = it }
        if (action == "orchestratorGet" || action == "orchestratorPost") {
            val rows = data.optJSONArray("rows") ?: return error("format")
            val slugPattern = Regex("[a-z0-9][a-z0-9._-]{1,118}-(low|medium|high|xhigh)")
            val namePattern = Regex("""[\p{L}\p{N} ._()+-]{1,90}""")
            val models = (0 until rows.length()).map { i ->
                val row = rows.optJSONObject(i) ?: return error("format")
                val slug = row.optString("slug")
                val name = row.optString("name")
                if (!slugPattern.matches(slug) || !namePattern.matches(name)) return error("format")
                mapOf<String, Any>("slug" to slug, "name" to name,
                    "planner" to row.optBoolean("planner"), "executor" to row.optBoolean("executor"))
            }
            for (role in listOf("planner", "executor")) {
                val slug = data.optString(role)
                if (models.none { it["slug"] == slug && it[role] == true }) return error("format")
                result[role] = slug
            }
            result["rows"] = models
            result["unavailable"] = data.optBoolean("unavailable")
        }
        if (action == "quota") {
            val rows = data.optJSONArray("rows") ?: return error("quotaFormat")
            if (rows.length() !in 1..2) return error("quotaFormat")
            val windows = hashSetOf<String>()
            result["rows"] = (0 until rows.length()).map { i ->
                val obj = rows.optJSONObject(i) ?: return error("quotaFormat")
                val window = obj.optString("window")
                if (window !in setOf("five", "weekly") || !windows.add(window)) return error("quotaFormat")
                val item = mutableMapOf<String, Any>("window" to window)
                (obj.opt("remaining") as? Number)?.toDouble()?.takeIf { it in 0.0..100.0 }?.let { item["remaining"] = it }
                (obj.opt("reset") as? Number)?.toLong()?.takeIf { it in 1577836800000L..4102444799999L }?.let { item["reset"] = it }
                if (item.size < 2) return error("quotaFormat")
                item
            }
        }
        return result
    }

    fun readFrame(reader: Reader): String? {
        val frame = StringBuilder()
        while (frame.length <= 16384) {
            val c = reader.read()
            if (c == -1) return null
            if (c == 10) return frame.toString()
            frame.append(c.toChar())
        }
        return null
    }

    /** Only a fixed subcommand, never a login code, URL, prompt or shell script in argv. */
    fun argv(template: List<String>, action: String, expand: (String) -> String): List<String> {
        require(action in actions)
        val before = template.indexOf("{GUEST_ENV}")
        require(before > 0 && template.take(before).contains("/usr/bin/env"))
        // /usr/bin/env -i discards ProcessBuilder's environment. Put the
        // fixed Android ownership marker after -i so the profile and the
        // separate status/login path see the same private runtime.
        return template.take(before).map(expand) + listOf(
            expand("DSH_GO_RUNTIME_ROOT={ROOTFS}"),
            "/usr/local/bin/node", "/opt/dsh-app/auth/agy-control.mjs", action,
        )
    }
}
