package io.github.ccch1mneyyy.dsh_app.phone.a11y

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OverlaySteerEntryTest {
    @Test fun requestIsSentOncePerEditingSession() {
        var editing = false
        var requests = 0
        val entry = OverlaySteerEntry({ editing }) { requests++; editing = true }
        assertTrue(entry.activate(true, true))
        assertFalse(entry.activate(true, true))
        assertEquals(1, requests)
        editing = false
        assertTrue(entry.activate(true, true))
        assertEquals(2, requests)
    }

    @Test fun denialDoesNotGrantEditingOrConsumeAnotherPress() {
        var editing = false
        var requests = 0
        val entry = OverlaySteerEntry({ editing }) { if (++requests > 1) editing = true }
        assertFalse(entry.activate(true, true))
        assertFalse(editing)
        assertTrue(entry.activate(true, true))
        assertEquals(2, requests)
    }

    @Test fun invisibleDisabledOrDetachedNeverAct() {
        val entry = OverlaySteerEntry({ false }) { error("request must not run") }
        assertFalse(entry.activate(true, false))
        assertFalse(entry.activate(false, true))
        assertFalse(entry.activate(false, false))
    }

    @Test fun editingFieldKeepsItsOrdinaryNativeClick() {
        val entry = OverlaySteerEntry({ true }) { error("already editing") }
        assertFalse(entry.activate(true, true))
    }
}
