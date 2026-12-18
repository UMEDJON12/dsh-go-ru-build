package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PrivacyGuestTest {
    @get:Rule val folder = TemporaryFolder()

    private val normal = "exec /usr/local/bin/dsh web --patch /etc/dsh-app/dsh-web.patch.yml " +
        "--patch /opt/dsh-app/search.patch.yml --host 127.0.0.1 --port 3080 --no-open"

    @Test fun appliesLastAndRemainsCompatibleWithDirectEngine() {
        val secured = requireNotNull(PrivacyGuest.launchArg(normal, safe = false))
        assertEquals(normal, secured.replace(" --patch ${PrivacyGuest.PATCH}", ""))
        assertTrue(secured.contains("--patch /opt/dsh-app/search.patch.yml --patch ${PrivacyGuest.PATCH} --host"))
        assertTrue(PrivacyGuest.PATCH in DirectLaunch.webArguments("echo \$\$ > /tmp/dsh-web.pid; $secured"))
        assertNull(PrivacyGuest.launchArg(secured, safe = false))
        assertNull(PrivacyGuest.launchArg("/usr/bin/env", safe = false))
    }

    @Test fun rescueLaunchHasTheSameRequiredPolicy() {
        val rescue = requireNotNull(SafeMode.profileArg(normal, safe = true))
        val secured = requireNotNull(PrivacyGuest.launchArg(rescue, safe = true))
        assertTrue(secured.contains("--patch ${SafeMode.OVERLAY}"))
        assertTrue(secured.contains("--patch ${PrivacyGuest.PATCH} --host"))
        assertNull(PrivacyGuest.launchArg(rescue, safe = false))
    }

    @Test fun newAndExistingHomesGetSameOffPolicyWithoutChangingTheirData() {
        val rootfs = folder.newFolder("rootfs")
        PrivacyGuest.prepare(rootfs, sessionLogAllowed = false)
        val overlay = File(rootfs, PrivacyGuest.PATCH.removePrefix("/"))
        val expectedOff = overlay.readText()
        assertTrue(expectedOff.contains("- id: session-log-deepseek\n  disabled: true"))
        val custom = File(rootfs, "root/.dsh/cordis.patch.yml")
        assertTrue(custom.parentFile!!.mkdirs())
        val existing = "- id: session-log-deepseek\n  config: { enabled: true }\n- id: dsh-agy-link\n"
        custom.writeText(existing)
        PrivacyGuest.prepare(rootfs, sessionLogAllowed = true)
        assertTrue(overlay.readText().contains("- id: session-log-deepseek\n  disabled: false\n  config:\n    enabled: true"))
        assertTrue(overlay.readText().contains("- id: product-analytics\n  disabled: true"))
        PrivacyGuest.prepare(rootfs, sessionLogAllowed = false)
        assertEquals(expectedOff, overlay.readText())
        assertEquals(existing, custom.readText())
        assertFalse(overlay.readText().contains("dsh-agy-link"))
    }

    @Test fun replacingTheManagedOverlayDoesNotFollowAnExistingSymlink() {
        val rootfs = folder.newFolder("symlink")
        val overlay = File(rootfs, PrivacyGuest.PATCH.removePrefix("/"))
        assertTrue(overlay.parentFile!!.mkdirs())
        val untouched = folder.newFile("original").apply { writeText("user data") }
        Files.createSymbolicLink(overlay.toPath(), untouched.toPath())
        PrivacyGuest.prepare(rootfs, sessionLogAllowed = false)
        assertFalse(Files.isSymbolicLink(overlay.toPath()))
        assertEquals("user data", untouched.readText())
    }
}
