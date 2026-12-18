package io.github.ccch1mneyyy.dsh_app.companion

import org.junit.Assert.assertEquals
import org.junit.Test

class CompanionNotificationNameTest {
    @Test fun localizedFallbackAppliesOnlyToAbsentSpeakerNames() {
        assertEquals("Кита", companionNotificationName(null, "Кита"))
        assertEquals("Кита", companionNotificationName("   ", "Кита"))
        assertEquals("Companion", companionNotificationName("Companion", "Кита"))
        assertEquals("Моё имя", companionNotificationName("Моё имя", "Companion"))
    }
}
