package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.File
import java.nio.file.Files

/** App-owned launch policy, not a migration of DSH_HOME or of user plug-ins. */
internal object PrivacyGuest {
    const val PATCH = "/opt/dsh-app/ru-privacy.patch.yml"
    const val CONSENT_KEY = "flutter.ru_local_session_log_consent"
    const val TELEMETRY_ENV = "DSH_TELEMETRY_DISABLED"

    fun patchText(sessionLogAllowed: Boolean) = buildString {
        // DSH_TELEMETRY_DISABLED covers only session-telemetry-otel, not
        // the official DeepSeek request extension or desktop product analytics.
        append("- id: session-log-deepseek\n")
        if (sessionLogAllowed) {
            append("  disabled: false\n  config:\n    enabled: true\n")
        } else {
            append("  disabled: true\n")
        }
        append("- id: desktop-product-telemetry\n  disabled: true\n")
        append("- id: product-analytics\n  disabled: true\n")
    }

    fun prepare(rootfs: File, sessionLogAllowed: Boolean) {
        // Do not follow a symlink into the user home while creating the overlay.
        for (relative in listOf("opt", "opt/dsh-app")) {
            val dir = File(rootfs, relative)
            check(!Files.isSymbolicLink(dir.toPath()) && (dir.isDirectory || dir.mkdir())) {
                "cannot prepare the local engine privacy overlay"
            }
        }
        SafeMode.writeAtomic(File(rootfs, PATCH.removePrefix("/")), patchText(sessionLogAllowed))
    }

    /** Insert after the other overlays, before DSH's own --host argument. */
    fun launchArg(arg: String, safe: Boolean): String? {
        val profile = if (safe) SafeMode.SAFE_PROFILE_ARGS else SafeMode.NORMAL_PROFILE_ARGS
        val dsh = "exec /usr/local/bin/dsh $profile "
        val start = arg.indexOf(dsh)
        if (start < 0) return null
        val host = arg.indexOf(" --host 127.0.0.1 ", start + dsh.length - 1)
        if (host < 0 || arg.contains(PATCH)) return null
        return arg.substring(0, host) + " --patch $PATCH" + arg.substring(host)
    }
}
