package io.github.ccch1mneyyy.dsh_app.pet

import android.test.InstrumentationTestCase
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.ImageButton
import io.github.ccch1mneyyy.dsh_app.R
import io.github.ccch1mneyyy.dsh_app.i18n.AppStrings
import java.util.concurrent.FutureTask

/** The real native bar with a fake recorder listener. No overlay, microphone
 * permission or network access required. Run on an Android device. */
@Suppress("DEPRECATION")
class Ru4AskAccessibilityTest : InstrumentationTestCase() {
    fun testTheMicCanStartFinishAndCancelWithoutSendingTheDraft() {
        val task = FutureTask {
            val context = instrumentation.targetContext
            val events = mutableListOf<String>()
            lateinit var bar: AskBarView
            bar = AskBarView(context, object : AskBarView.Listener {
                override fun onSend(text: String) { events += "send" }
                override fun onSwitch() = Unit
                override fun onDraft(text: String) = Unit
                override fun onClose() = Unit
                override fun onIme(overlap: Int, visible: Boolean) = Unit
                override fun onOpenRoom() = Unit
                override fun onMic(down: Boolean, cancelled: Boolean) {
                    events += when {
                        down -> "start"
                        cancelled -> "cancel"
                        else -> "finish"
                    }
                    if (down) bar.recordingStarted() else bar.setState(listening = false)
                }
            }, motion = false)
            bar.input.setText("draft")
            fun descendants(parent: ViewGroup): List<View> = buildList {
                for (i in 0 until parent.childCount) {
                    val child = parent.getChildAt(i)
                    add(child)
                    if (child is ViewGroup) addAll(descendants(child))
                }
            }
            fun key(id: Int) = descendants(bar).single { it.contentDescription == AppStrings.get(context, id) }
            val mic = key(R.string.pet_ask_mic_start)
            val send = key(R.string.pet_ask_send)
            assertEquals(ImageButton::class.java.name, mic.accessibilityClassName)
            assertTrue(send.isEnabled)
            assertTrue(mic.performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null))
            assertSame(mic, key(R.string.pet_ask_mic_stop))
            assertFalse(send.isEnabled)
            assertTrue(mic.isLongClickable)
            assertTrue(mic.performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null))
            assertTrue(send.isEnabled)
            assertFalse(mic.isLongClickable)
            assertSame(mic, key(R.string.pet_ask_mic_start))
            assertTrue(mic.performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null))
            assertTrue(mic.performAccessibilityAction(AccessibilityNodeInfo.ACTION_LONG_CLICK, null))
            // A physical hold remains one start and one release. It cannot
            // also be toggled by a simultaneous accessibility activation.
            fun touch(action: Int) {
                val event = MotionEvent.obtain(0L, 0L, action, 0f, 0f, 0)
                try {
                    assertTrue(mic.dispatchTouchEvent(event))
                } finally {
                    event.recycle()
                }
            }
            touch(MotionEvent.ACTION_DOWN)
            mic.performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null)
            touch(MotionEvent.ACTION_UP)
            bar.setState(sending = true)
            assertFalse(mic.isEnabled)
            mic.performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null)
            assertEquals(listOf("start", "finish", "start", "cancel", "start", "finish"), events)
            assertEquals("draft", bar.input.text.toString())
        }
        instrumentation.runOnMainSync(task)
        task.get()
    }
}
