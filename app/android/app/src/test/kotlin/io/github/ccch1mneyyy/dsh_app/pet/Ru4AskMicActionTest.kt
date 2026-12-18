package io.github.ccch1mneyyy.dsh_app.pet

import org.junit.Assert.*
import org.junit.Test

class Ru4AskMicActionTest {
    @Test fun activationUsesTheRecorderStateRatherThanTheLastRequestedState() {
        fun click(active: Boolean) = AskMicAction.forActivation(active, busy = false, held = false, cancel = false)
        assertEquals(AskMicAction.START, click(false))
        // Permission refused, interrupted, or timed out: another click starts,
        // rather than trying to finish a recording which never existed.
        assertEquals(AskMicAction.START, click(false))
        assertEquals(AskMicAction.FINISH, click(true))
        assertEquals(AskMicAction.START, click(false))
        assertTrue(AskMicAction.START.down)
        assertFalse(AskMicAction.FINISH.down)
        assertFalse(AskMicAction.FINISH.cancelled)
    }

    @Test fun longClickCancelsOnlyAnActiveRecording() {
        assertNull(AskMicAction.forActivation(false, busy = false, held = false, cancel = true))
        val action = AskMicAction.forActivation(true, busy = false, held = false, cancel = true)
        assertEquals(AskMicAction.CANCEL, action)
        assertFalse(action!!.down)
        assertTrue(action.cancelled)
    }

    @Test fun semanticActionsCannotRaceARealHoldOrASend() {
        for (active in listOf(true, false)) for (cancel in listOf(true, false)) {
            assertNull(AskMicAction.forActivation(active, busy = true, held = false, cancel = cancel))
            assertNull(AskMicAction.forActivation(active, busy = false, held = true, cancel = cancel))
        }
        assertFalse(AskBarView.canSend("ready", problem = false, sending = false, listening = true))
    }
}
