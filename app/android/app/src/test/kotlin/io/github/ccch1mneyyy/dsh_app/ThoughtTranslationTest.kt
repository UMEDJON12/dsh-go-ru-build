// SPDX-License-Identifier: AGPL-3.0-only
package io.github.ccch1mneyyy.dsh_app

import io.github.ccch1mneyyy.dsh_app.mlkit.MlKitInitialization
import org.junit.Assert.*
import org.junit.Test

class ThoughtTranslationTest {
    @Test fun translationAndOcrShareOneInitializationInEitherOrder() {
        for (order in listOf(listOf("translation", "ocr"), listOf("ocr", "translation"))) {
            val initializer = MlKitInitialization()
            val calls = mutableListOf<String>()
            val gate = TranslationGate()
            for (client in order + "scanner" + "translation") {
                if (client != "translation" || gate.needsSdk("download", requested = false)) {
                    initializer.ensureInitialized { calls.add(client) }
                }
            }
            assertEquals(order.take(1), calls)
        }
    }

    @Test fun noSdkBeforeFirstRequestAndExplicitModelActionBootstrapsWithoutPriorOcr() {
        val gate = TranslationGate()
        assertFalse(gate.needsSdk("status", requested = false))
        assertTrue(gate.needsSdk("download", requested = false))
        assertTrue(gate.needsSdk("status", requested = true))
        assertTrue(gate.needsSdk("delete", requested = true))
        assertNull(gate.ticket("Checking files"))
    }

    @Test fun statusAndDownloadNeverEnableTranslationBeforeInstallation() {
        val gate = TranslationGate()
        assertNull(gate.ticket("Checking files"))
        val first = gate.begin()!!
        assertNull(gate.begin())
        assertTrue(gate.complete(first, false))
        assertNull(gate.ticket("Checking files"))
        assertFalse(gate.complete(first, true))
        val retry = gate.begin()!!
        assertNull(gate.ticket("Checking files"))
        assertTrue(gate.complete(retry, true))
        assertNotNull(gate.ticket("Checking files"))
    }

    @Test fun removalImmediatelyInvalidatesInFlightResultEvenAfterReinstall() {
        val gate = TranslationGate()
        gate.complete(gate.begin()!!, true)
        val ticket = gate.ticket("Checking files")!!
        val deletion = gate.begin()!!
        assertFalse(gate.current(ticket))
        assertNull(gate.ticket("Checking files"))
        gate.complete(deletion, false)
        gate.complete(gate.begin()!!, true)
        assertFalse(gate.current(ticket))
        assertTrue(gate.current(gate.ticket("Checking files")!!))
    }

    @Test fun engineDetachDoesNotAdoptLateCallbacks() {
        val gate = TranslationGate()
        val id = gate.begin()!!
        gate.detach()
        assertFalse(gate.complete(id, true))
        assertNull(gate.ticket("Checking files"))
    }

    @Test fun invalidArgumentsAreRejectedBeforeNativeInference() {
        val gate = TranslationGate()
        gate.complete(gate.begin()!!, true)
        assertNull(gate.ticket(null))
        assertNull(gate.ticket(" "))
        assertNull(gate.ticket("a".repeat(1025)))
        assertNotNull(gate.ticket("a".repeat(1024)))
    }

    @Test fun chineseIsAnExplicitOptionalSecondModelAndNeverBlocksEnglish() {
        val ru = TranslationGate()
        val zh = TranslationGate()
        val sample = "文件已保存"
        assertNull(TranslationTickets.issue(sample, ru, zh))
        ru.complete(ru.begin()!!, true)
        val english = TranslationTickets.issue("File is ready", ru, null)!!
        val loading = zh.begin()!!
        assertTrue(english.valid())
        assertNull(TranslationTickets.issue(sample, ru, zh))
        zh.complete(loading, true)
        val pair = TranslationTickets.issue(sample, ru, zh)!!
        assertTrue(pair.valid())
        val deletion = zh.begin()!!
        assertFalse(pair.valid())
        assertTrue(english.valid())
        zh.complete(deletion, false)
        assertNull(TranslationTickets.issue(sample, ru, zh))
        assertNotNull(TranslationTickets.issue("New file", ru, null))
    }

    @Test fun removingRussianInvalidatesBothTranslationsEvenWhenChineseRemainsInstalled() {
        val ru = TranslationGate()
        val zh = TranslationGate()
        ru.complete(ru.begin()!!, true)
        zh.complete(zh.begin()!!, true)
        val pair = TranslationTickets.issue("正在核对", ru, zh)!!
        val english = TranslationTickets.issue("Checking", ru, null)!!
        ru.complete(ru.begin()!!, false)
        assertFalse(pair.valid())
        assertFalse(english.valid())
        assertNull(TranslationTickets.issue("正在核对", ru, zh))
        ru.complete(ru.begin()!!, true)
        assertFalse(pair.valid())
        assertTrue(TranslationTickets.issue("重新验证", ru, zh)!!.valid())
    }
}
