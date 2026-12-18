package io.github.ccch1mneyyy.dsh_app.islands

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RussianDshWebTest {
    @Test fun exactOriginsOnly() {
        for (origin in listOf("https://example.org", "https://example.org:8443",
            "http://127.0.0.1:3080", "http://localhost", "http://[::1]:3000")) {
            assertEquals(origin, RussianDshWeb.origin(origin))
        }
    }

    @Test fun noCredentialsWildcardsOrInsecureRemoteHosts() {
        for (origin in listOf(null, "*", "https://*.example.org", "https://example.org/",
            "https://example.org?token=test", "https://example.org#fragment", "file:///foo",
            "https://user:pw@example.org", "http://localhost.example.org", "http://127.0.0.1:0",
            "http://example.org", "https://example.org:99999", "https://example.org:")) {
            assertNull(RussianDshWeb.origin(origin))
        }
    }
}
