package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.StringReader
import java.net.URLEncoder
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class AntigravityProtocolTest {
    private val protocol = AntigravityProtocol
    private val marker = "NOT_A_REAL_ACCOUNT_005"
    private val loopback = "http://localhost:51483/auth/callback"
    private val direct = "https://antigravity.google/oauth-callback"
    private fun url(redirect: String = loopback) =
        "https://accounts.google.com/o/oauth2/auth?client_id=fake.apps.googleusercontent.com&" +
        "redirect_uri=" + URLEncoder.encode(redirect, "UTF-8") + "&response_type=code&state=" + marker +
        "&code_challenge_method=S256&code_challenge=" + "Q".repeat(43)
    private fun frame(phase: String, address: String = url()) =
        JSONObject().put("phase", phase).put("browser", address).put("extra", marker).toString()

    @Test fun onlyPinnedLoginAddresses() {
        assertTrue(protocol.browserAddress(url(), false))
        assertTrue(protocol.browserAddress(url(loopback.replace("localhost", "127.0.0.1")), false))
        assertTrue(protocol.browserAddress(url(direct), true))
        assertFalse(protocol.browserAddress(url(direct), false))
        assertFalse(protocol.browserAddress(url(), true))
        for (invalid in listOf(
            url().replace("accounts.google.com", "accounts.google.com.evil.invalid"),
            url().replace("https://", "http://"), url().replace("S256", "plain"),
            url() + "&state=previous", url() + "#other", url() + "&secret=test",
            url("http://127.0.0.1:51121/oauth-callback"), url("http://10.0.0.1:51121/auth/callback"),
            url("http://localhost:0/auth/callback"), url("http://localhost:51121/auth/callback?stay=yes"),
        )) assertFalse(protocol.browserAddress(invalid, false))
    }

    @Test fun launchIsLocalOnlyAndNoDataInStage() {
        val launched = mutableListOf<String>()
        val phases = mutableListOf<String>()
        val result = protocol.consume(frame("browser"), "connect", { launched.add(it) }, { phases.add(it) })
        assertNull(result)
        assertEquals(listOf(url()), launched)
        assertEquals(listOf("browser"), phases)
        assertFalse(phases.toString().contains(marker))
        for (action in listOf("status", "quota", "manual", "disconnect")) {
            val blocked = protocol.consume(frame("browser"), action, { launched.add(it) }, { phases.add(it) })
            assertNotNull(blocked?.get("error"))
        }
        assertEquals(1, launched.size)
        assertEquals(1, phases.size)
    }

    @Test fun inabilityToLaunchIsReportedWithoutUrl() {
        val result = protocol.consume(frame("manual", url(direct)), "manual", { false }, { fail() })
        assertEquals(mapOf("error" to "browser"), result)
        assertFalse(result.toString().contains(marker))
    }

    @Test fun terminalEventsAndErrorsAreAllowlisted() {
        val success = JSONObject().put("done", true).put("state", "connected")
            .put("account", marker).put("notice", marker).put("browser", url())
        fun decode(data: String) = protocol.consume(data, "status", { fail(); false }, { fail() })
        assertEquals(mapOf("state" to "connected"), decode(success.toString()))
        for (data in listOf(success.put("error", marker).toString(), marker, "{}", "x".repeat(16500))) {
            val projected = decode(data)
            assertNotNull(projected?.get("error"))
            assertFalse(projected.toString().contains(marker))
        }
        for (kind in listOf("network", "port", "auth", "timeout", "cancelled", "install", "unverified", "storage")) {
            assertEquals(mapOf("error" to kind), decode(success.put("error", kind).toString()))
        }
    }

    @Test fun quotaProjectsOnlySafeBucketsAndNumbers() {
        val row = JSONObject().put("window", "weekly").put("remaining", 0.5).put("reset", 1800000000000L)
            .put("user", marker)
        val list = JSONArray().put(row)
        val data = JSONObject().put("done", true).put("state", "connected").put("rows", list)
        fun decode() = protocol.consume(data.toString(), "quota", { fail(); false }, { fail() })
        val result = decode()!!
        assertEquals("connected", result["state"])
        assertFalse(result.toString().contains(marker))
        assertEquals(listOf(mapOf("window" to "weekly", "remaining" to 0.5, "reset" to 1800000000000L)), result["rows"])
        list.put(row)
        assertEquals("quotaFormat", decode()!!["error"])
        list.remove(1)
        row.put("remaining", -1).put("reset", 10)
        assertEquals("quotaFormat", decode()!!["error"])
        row.put("window", "unexpected").put("remaining", 9)
        assertEquals("quotaFormat", decode()!!["error"])
    }

    @Test fun shortFramesOnly() {
        assertEquals("small", protocol.readFrame(StringReader("small\nignored")))
        assertNull(protocol.readFrame(StringReader("n".repeat(16385) + "\n")))
        assertNull(protocol.readFrame(StringReader("partial")))
    }

    @Test fun fixedProotArgvCarriesNeitherShellNorUntrustedAction() {
        val skeleton = listOf("{DIR}/libproot.so", "--rootfs={ROOTFS}", "/usr/bin/env", "-i",
            "HOME=/root", "{GUEST_ENV}", "/bin/sh", "-c", "dsh web")
        for (action in protocol.actions) {
            val args = protocol.argv(skeleton, action) { it.replace("{DIR}", "/app").replace("{ROOTFS}", "/native") }
            assertEquals("/app/libproot.so", args.first())
            assertFalse(args.contains("/bin/sh"))
            val guest = args.drop(args.indexOf("-i") + 1).dropLast(3)
            assertEquals(listOf("HOME=/root", "DSH_GO_RUNTIME_ROOT=/native"), guest)
            assertEquals(1, args.count { it.startsWith("DSH_GO_RUNTIME_ROOT=") })
            assertEquals(listOf("/usr/local/bin/node", "/opt/dsh-app/auth/agy-control.mjs", action), args.takeLast(3))
        }
        assertThrows(IllegalArgumentException::class.java) { protocol.argv(skeleton, "quota; unwanted") { it } }
        assertThrows(IllegalArgumentException::class.java) { protocol.argv(emptyList(), "quota") { it } }
    }

    @Test fun launcherNamesOnlyExplicitActivityAndHasNoDataOrCommands() {
        val text = QuotaLauncher.LUA
        assertTrue(text.contains("com.umedjon.dshgo.ru"))
        assertTrue(text.contains(QuotaLauncher.ACTION))
        assertTrue(text.contains("service.startActivity"))
        for (forbidden in listOf("access_token", "refresh_token", "client_secret", "http:", "https:",
            "putExtra", "getContentResolver", "os.execute", "/sdcard/", "startService", "sendBroadcast")) {
            assertFalse(text.contains(forbidden))
        }
        for (path in listOf("primary:解说/Плагины", "primary:Jieshuo/plugins", "primary:解说/插件/Узнать лимит Gemini"))
            assertTrue(QuotaLauncher.allowed(path))
        for (path in listOf("primary:", "primary:Download", "primary:解说", "secondary:Jieshuo/plugins",
            "primary:Jieshuo/plugins/other", "primary:Jieshuo/plugins/../plugins"))
            assertFalse(QuotaLauncher.allowed(path))
    }
}
