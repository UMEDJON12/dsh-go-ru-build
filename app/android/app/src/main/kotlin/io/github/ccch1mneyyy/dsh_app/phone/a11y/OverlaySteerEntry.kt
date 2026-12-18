package io.github.ccch1mneyyy.dsh_app.phone.a11y

/**
 * Entry into a non-focusable, display-only steering field. Only the owner
 * may authorize editing; an accessibility tap never sets the state itself.
 * The controller can refuse during teardown, a stop, or an ownership change.
 */
internal class OverlaySteerEntry(
    private val editing: () -> Boolean,
    private val request: () -> Unit,
) {
    fun activate(enabled: Boolean, shown: Boolean): Boolean {
        if (!enabled || !shown || editing()) return false
        request()
        return editing()
    }
}
