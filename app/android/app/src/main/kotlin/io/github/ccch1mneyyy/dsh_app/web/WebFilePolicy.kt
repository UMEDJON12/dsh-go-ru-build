package io.github.ccch1mneyyy.dsh_app.web

import java.net.URI
import java.util.Locale

/** Parsing and filtering only: no filesystem reads, grants or Android dependencies. */
internal object WebFilePolicy {
    const val FALLBACK_CHROME_MOBILE_UA =
        "Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"

    private val mime = Regex("""^[a-z0-9!#$&^_.+-]+/([a-z0-9!#$&^_.+-]+|[*])$""")
    private val wvToken = Regex(""";\s*wv\b""", RegexOption.IGNORE_CASE)
    private val versionToken = Regex("""\bVersion/\d+(?:\.\d+)*\s*""", RegexOption.IGNORE_CASE)
    private val multiSpace = Regex("""\s{2,}""")
    private val whatsappWeekDir = Regex("""^\d{6}$""")

    private val voiceExtensions = setOf("opus", "ogg", "m4a", "mp3", "wav", "aac", "amr", "flac")
    private val archiveAndLogExtensions = setOf("zip", "txt", "log", "json", "md", "apk")
    private val tempExtensions = setOf("tmp", "part", "crdownload")

    private val recentRoots = listOf(
        "Download",
        "Download/Telegram",
        "Documents",
        "Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Voice Notes",
        "WhatsApp/Media/WhatsApp Voice Notes",
        "Telegram",
    )

    private val voiceRoots = listOf(
        "Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Voice Notes",
        "WhatsApp/Media/WhatsApp Voice Notes",
        "Telegram",
        "Download/Telegram",
        "Download",
        "Music",
        "Recordings",
    )

    private val archiveRoots = listOf(
        "Download",
        "Download/Telegram",
        "Documents",
        "Telegram",
    )

    private val allSearchRoots = listOf(
        "Download",
        "Download/Telegram",
        "Documents",
        "DCIM",
        "Pictures",
        "Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Voice Notes",
        "WhatsApp/Media/WhatsApp Voice Notes",
        "Telegram",
        "Music",
        "Recordings",
    )

    fun acceptTypes(raw: List<String>, extensionType: (String) -> String?): List<String> {
        val types = raw.flatMap { it.split(',') }.mapNotNull {
            val value = it.trim().lowercase(Locale.ROOT)
            if (value.startsWith('.')) extensionType(value.drop(1)) else value
        }.filter { it == "*/*" || mime.matches(it) }.distinct()
        return if (types.isEmpty() || "*/*" in types) listOf("*/*") else types
    }

    fun isExternalContent(raw: String, appId: String): Boolean {
        val uri = runCatching { URI(raw) }.getOrNull() ?: return false
        val authority = uri.authority ?: return false
        return uri.scheme == "content" && authority.isNotEmpty() &&
            authority != appId && !authority.startsWith(appId + ".")
    }

    fun sanitizeChromeUserAgent(raw: String?): String {
        val trimmed = raw?.trim().orEmpty()
        if (trimmed.isEmpty() || !trimmed.contains("Chrome/", ignoreCase = true)) {
            return FALLBACK_CHROME_MOBILE_UA
        }
        val cleaned = trimmed
            .replace(wvToken, "")
            .replace(versionToken, "")
            .replace(multiSpace, " ")
            .trim()
        return if (cleaned.contains("Chrome/", ignoreCase = true)) cleaned else FALLBACK_CHROME_MOBILE_UA
    }

    fun searchRelativeRoots(category: String, hasQuery: Boolean): List<String> {
        if (hasQuery) return allSearchRoots
        return when (category.lowercase(Locale.ROOT)) {
            "voice" -> voiceRoots
            "archives" -> archiveRoots
            "all" -> allSearchRoots
            else -> recentRoots
        }
    }

    fun matchesSearchCategory(fileName: String, category: String): Boolean {
        if (fileName.isEmpty() || fileName.startsWith('.')) return false
        val ext = fileName.substringAfterLast('.', "").lowercase(Locale.ROOT)
        if (ext in tempExtensions) return false
        return when (category.lowercase(Locale.ROOT)) {
            "voice" -> ext in voiceExtensions
            "archives" -> ext in archiveAndLogExtensions
            else -> true
        }
    }

    fun matchesSearchQuery(fileName: String, fullPath: String, query: String): Boolean {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return true
        val lowerQuery = trimmed.lowercase(Locale.ROOT)
        return if (lowerQuery.contains('/')) {
            fullPath.lowercase(Locale.ROOT).contains(lowerQuery)
        } else {
            fileName.lowercase(Locale.ROOT).contains(lowerQuery)
        }
    }

    fun friendlyParentName(parentName: String?, grandParentName: String?): String {
        val parent = parentName.orEmpty()
        if (parent.isEmpty()) return ""
        if (whatsappWeekDir.matches(parent) && grandParentName == "WhatsApp Voice Notes") {
            return "WhatsApp Voice Notes"
        }
        return parent
    }

    fun normalizeDirectPathQuery(raw: String): String? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null
        val path = when {
            trimmed.startsWith("file://", ignoreCase = true) ->
                runCatching { URI(trimmed).path }.getOrNull() ?: trimmed.removePrefix("file://")
            trimmed.startsWith("/") -> trimmed
            else -> return null
        }
        return path.takeIf { it.startsWith("/") }
    }

    fun isPrivateAppPath(canonicalPath: String, dataDirCanonical: String?): Boolean {
        if (canonicalPath.isEmpty()) return true
        if (!dataDirCanonical.isNullOrEmpty()) {
            val base = dataDirCanonical.trimEnd('/')
            if (canonicalPath == base || canonicalPath.startsWith("$base/")) return true
        }
        return canonicalPath.startsWith("/data/data/") || canonicalPath.startsWith("/data/user/")
    }
}
