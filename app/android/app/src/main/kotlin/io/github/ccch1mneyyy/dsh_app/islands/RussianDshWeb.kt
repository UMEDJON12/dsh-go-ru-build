package io.github.ccch1mneyyy.dsh_app.islands

import java.net.URI

/** DSH's own shell locale hook, read before the web client's first render.
 * No Android object is exposed to JS. The stored Host preference still wins. */
internal object RussianDshWeb {
    fun origin(input: String?): String? {
        val raw = input ?: return null
        val url = runCatching { URI(raw) }.getOrNull() ?: return null
        val host = url.host ?: return null
        if (url.rawUserInfo != null || url.rawQuery != null || url.rawFragment != null ||
            !url.rawPath.isNullOrEmpty() || url.port == 0 || url.port > 65535) return null
        if (url.scheme != "https" && !(url.scheme == "http" &&
            host in setOf("localhost", "[::1]", "127.0.0.1"))) return null
        val port = if (url.port < 0) "" else ":" + url.port
        return raw.takeIf { it == url.scheme + "://" + host + port }
    }

    const val START_SCRIPT = """(() => {
      if (window.top !== window || window.__DSH_LOCALE__ !== undefined) return;
      window.__DSH_LOCALE__ = Object.freeze({
        read: async () => ({languages: ['ru'], preference: null}),
        onChange() {}
      });
    })();"""
}
