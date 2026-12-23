package io.github.ccch1mneyyy.dsh_app.i18n

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AppStringsTest {
    @Test fun russianEditionDefaultsToRussianWithoutOverridingSavedChoice() {
        assertEquals("ru", AppStrings.preferredLanguage(null, russianEdition = true))
        assertEquals("ru", AppStrings.preferredLanguage("unknown", russianEdition = true))
        assertEquals("en", AppStrings.preferredLanguage("en", russianEdition = true))
        assertEquals("zh", AppStrings.preferredLanguage("zh", russianEdition = true))
        assertNull(AppStrings.preferredLanguage("system", russianEdition = true))
        assertNull(AppStrings.preferredLanguage(null, russianEdition = false))
    }

    @Test fun systemUsesFirstSupportedLanguageAsInFlutter() {
        assertEquals("ru", AppStrings.resolveSystemLanguage(listOf("tg", "ru", "en")))
        assertEquals("en", AppStrings.resolveSystemLanguage(listOf("en", "ru")))
        assertEquals("es", AppStrings.resolveSystemLanguage(listOf("es", "zh", "ru")))
        assertEquals("ko", AppStrings.resolveSystemLanguage(listOf("tg", "ko-KR", "ja")))
        assertEquals("ja", AppStrings.preferredLanguage("ja", russianEdition = true))
        assertEquals("en", AppStrings.resolveSystemLanguage(listOf("fa", "fr")))
        assertEquals("zh", AppStrings.resolveSystemLanguage(emptyList()))
    }
}
