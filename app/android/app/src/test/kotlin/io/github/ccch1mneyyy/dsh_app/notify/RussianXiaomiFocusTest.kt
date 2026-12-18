package io.github.ccch1mneyyy.dsh_app.notify

import io.github.ccch1mneyyy.dsh_app.phone.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RussianXiaomiFocusTest {
    @Test fun russianChipIsNotTruncatedAndLockScreenRetainsOnlyPublicText() {
        val content = LiveContent(
            kind = LiveContent.Kind.PHONE,
            title = "Частная беседа",
            text = "Содержимое сообщения",
            chip = "Действует",
            focusChip = "Работа",
            publicText = "DSH управляет телефоном",
            locale = "ru",
        )
        val actions = listOf(XiaomiFocus.ActionRef("focus_action_0", "Остановить"))
        val unlocked = XiaomiFocus.param(content, protocolVersion = 3, actions = actions)
        val locked = XiaomiFocus.param(content, locked = true, protocolVersion = 3, actions = actions)

        fun v2(json: String) = (Json.parse(json) as Map<*, *>)["param_v2"] as Map<*, *>
        assertEquals("Работа", v2(unlocked)["aodTitle"])
        assertEquals("Работа", v2(locked)["aodTitle"])
        assertEquals("DSH управляет телефоном", v2(locked)["ticker"])
        assertFalse(locked.contains("Частная беседа"))
        assertFalse(locked.contains("Содержимое сообщения"))
        assertNull(v2(locked)["actions"])
    }
    @Test fun pauseIsNotBusyAndUsesTheSameStatusOnTheLockScreen() {
        val pausedTitle = "Управление телефоном приостановлено"
        val paused = LiveContent(
            kind = LiveContent.Kind.PHONE, title = pausedTitle,
            text = "Текущее приложение", publicText = pausedTitle,
            chip = "Пауза", focusChip = "Пауза", sinceMs = 100L, phonePaused = true, locale = "ru",
        )
        assertFalse(paused.busy)
        assertNull(paused.clockSinceMs)
        assertTrue(paused.copy(phonePaused = false).busy)
        assertEquals(100L, paused.copy(phonePaused = false).clockSinceMs)
        val privateCard = (Json.parse(XiaomiFocus.param(paused)) as Map<*, *>)["param_v2"] as Map<*, *>
        val publicCard = (Json.parse(XiaomiFocus.param(paused, locked = true)) as Map<*, *>)["param_v2"] as Map<*, *>
        assertEquals("Пауза", privateCard["aodTitle"])
        assertEquals(pausedTitle, publicCard["ticker"])
    }

    @Test fun processingReplacesStaleApprovalTextBadgeAndActionsOnHyperOs() {
        val waiting = LiveContent(
            kind = LiveContent.Kind.WAITING, title = "Чат", text = "Нужно подтверждение",
            publicText = "Ожидает", chip = "Доступ", badgeCount = 2, requestId = "req",
            sessionId = "session", host = "local", locale = "ru",
        )
        val processing = waiting.duringApproval("Обработка")
        assertTrue(waiting.canApprove)
        assertFalse(processing.canApprove)
        assertEquals(0, processing.badgeCount)
        for (locked in listOf(true, false)) {
            val json = XiaomiFocus.param(processing, locked = locked)
            val v2 = (Json.parse(json) as Map<*, *>)["param_v2"] as Map<*, *>
            assertEquals("Обработка", (v2["baseInfo"] as Map<*, *>)["content"])
            assertNull(v2["actions"])
            assertFalse(json.contains("Нужно подтверждение"))
            assertFalse(json.contains("+2"))
        }
    }

}
