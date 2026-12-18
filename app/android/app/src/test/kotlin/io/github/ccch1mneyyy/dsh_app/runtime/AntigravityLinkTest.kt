package io.github.ccch1mneyyy.dsh_app.runtime

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AntigravityLinkTest {
    @Test fun onlyVerifiedPluginEntersTheActiveOverlay() {
        val yaml = AppAuthGuest.patchYaml(true)
        assertTrue(yaml.contains("id: dsh-app-auth"))
        assertEquals(1, yaml.lineSequence().count { it.endsWith("id: dsh-agy-link-ru") })
        assertEquals(1, yaml.lineSequence().count { it.endsWith("/opt/dsh-app/auth/agy-profile.mjs") })
        assertFalse(AppAuthGuest.patchYaml(false).contains("agy-profile"))
        assertFalse(yaml.contains("/sdcard"))
        assertFalse(yaml.contains("token"))
        assertFalse(yaml.contains("secret"))
    }

    @Test fun manifestIncludesEveryLinkTransportOnlyOnce() {
        val modules = AntigravityAssets.modules
        assertEquals(modules.size, modules.toSet().size)
        assertTrue(modules.containsAll(listOf("agy-core.mjs", "agy-control.mjs", "agy-quota.mjs",
            "dsh-agy-link.mjs", "agy-diagnostic.mjs", "agy-acp.mjs", "agy-mcp.mjs", "agy-adapter.mjs", "agy-profile.mjs")))
        assertTrue(modules.all { Regex("[a-z-]+[.]mjs").matches(it) })
    }

    @Test fun noOverrideOfProfileOrRescueMode() {
        val normal = "/usr/local/bin/dsh web --port 3000"
        assertTrue(AppAuthGuest.launchArg(normal)!!.contains(" --patch " + AppAuthGuest.PATCH))
        assertEquals(null, AppAuthGuest.launchArg(normal + " --profile safe"))
        assertEquals(null, AppAuthGuest.launchArg("/usr/local/bin/dsh doctor"))
    }
}
