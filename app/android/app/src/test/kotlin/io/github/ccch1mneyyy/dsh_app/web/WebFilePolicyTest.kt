package io.github.ccch1mneyyy.dsh_app.web

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WebFilePolicyTest {
    @Test fun normalizesMimeListsAndExtensionsWithoutDiscardingFilters() {
        val types = WebFilePolicy.acceptTypes(listOf(" image/*, APPLICATION/PDF ", ".pdf", "image/*")) {
            if (it == "pdf") "application/pdf" else null
        }
        assertEquals(listOf("image/*", "application/pdf"), types)
    }

    @Test fun emptyOrUnknownAcceptUsesSystemAllFilesWithoutConstructingAnInvalidIntentType() {
        assertEquals(listOf("*/*"), WebFilePolicy.acceptTypes(emptyList()) { null })
        assertEquals(listOf("*/*"), WebFilePolicy.acceptTypes(listOf("", ".unknown", "image/*;bad")) { null })
        assertEquals(listOf("*/*"), WebFilePolicy.acceptTypes(listOf("image/*", "*/*")) { null })
    }

    @Test fun rejectsPrivateFilePathsOwnProvidersAndMalformedContentUris() {
        val app = "io.github.ccch1mneyyy.dsh_app"
        assertTrue(WebFilePolicy.isExternalContent("content://com.android.providers.downloads.documents/document/12", app))
        assertFalse(WebFilePolicy.isExternalContent("file:///data/user/0/" + app + "/private", app))
        assertFalse(WebFilePolicy.isExternalContent("content://" + app + ".files/private", app))
        assertFalse(WebFilePolicy.isExternalContent("content://" + app + "/private", app))
        assertFalse(WebFilePolicy.isExternalContent("content:///missing", app))
        assertFalse(WebFilePolicy.isExternalContent("https://example.com/file", app))
    }

    @Test fun sanitizesAndroidWebViewUserAgentForGoogleSignIn() {
        val raw = "Mozilla/5.0 (Linux; Android 15; Pixel 9 Build/AP3A; wv) " +
            "AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/133.0.6943.49 Mobile Safari/537.36"
        val cleaned = WebFilePolicy.sanitizeChromeUserAgent(raw)
        assertFalse(cleaned.contains("; wv"))
        assertFalse(cleaned.contains("Version/4.0"))
        assertTrue(cleaned.contains("Chrome/133.0.6943.49"))
        assertEquals(WebFilePolicy.FALLBACK_CHROME_MOBILE_UA, WebFilePolicy.sanitizeChromeUserAgent(""))
    }

    @Test fun filtersCategoriesQueriesAndWhatsappWeekFolderNames() {
        assertTrue(WebFilePolicy.matchesSearchCategory("PTT-20261230-WA0001.opus", "voice"))
        assertTrue(WebFilePolicy.matchesSearchCategory("clip.M4A", "voice"))
        assertFalse(WebFilePolicy.matchesSearchCategory("report.zip", "voice"))
        assertTrue(WebFilePolicy.matchesSearchCategory("dsh_for_review.zip", "archives"))
        assertTrue(WebFilePolicy.matchesSearchCategory("crash.log", "archives"))
        assertFalse(WebFilePolicy.matchesSearchCategory("photo.jpg", "archives"))
        assertFalse(WebFilePolicy.matchesSearchCategory(".nomedia", "recent"))
        assertFalse(WebFilePolicy.matchesSearchCategory("draft.tmp", "recent"))
        assertTrue(WebFilePolicy.matchesSearchQuery("dsh_for_review.zip", "/sdcard/Download/dsh_for_review.zip", "FOR_REVIEW"))
        assertTrue(WebFilePolicy.matchesSearchQuery("PTT.opus", "/sdcard/Telegram/PTT.opus", "telegram/ptt"))
        assertEquals("WhatsApp Voice Notes", WebFilePolicy.friendlyParentName("202652", "WhatsApp Voice Notes"))
        assertEquals("Download", WebFilePolicy.friendlyParentName("Download", "0"))
        assertEquals("/sdcard/Download/a.zip", WebFilePolicy.normalizeDirectPathQuery("file:///sdcard/Download/a.zip"))
        assertEquals("/sdcard/Download/a.zip", WebFilePolicy.normalizeDirectPathQuery(" /sdcard/Download/a.zip "))
        assertTrue(WebFilePolicy.isPrivateAppPath("/data/user/0/com.app/files/secret", "/data/user/0/com.app"))
        assertFalse(WebFilePolicy.isPrivateAppPath("/storage/emulated/0/Download/a.zip", "/data/user/0/com.app"))
    }
}
