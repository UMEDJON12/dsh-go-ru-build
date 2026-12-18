package io.github.ccch1mneyyy.dsh_app.phone.a11y

import android.test.InstrumentationTestCase
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import android.widget.EditText

/** Local in-memory widget. Does not connect to a service or send any command. */
@Suppress("DEPRECATION")
class OverlayEntryNodeTest : InstrumentationTestCase() {
    fun testCollapsedAndEditingExposeOneCorrectlyNamedControl() {
        instrumentation.runOnMainSync {
            val hint = "Уточнить задание"
            val labels = OverlayCapsule.Strings(
                "Свернуть", "Развернуть", "Свернуть", "Пауза", "Продолжить", "Стоп", "Назад", "Остановить",
                hint, "Отправить", "Разрешения", "Проверить", "Свернуть окно", "Удерживайте", ", ",
                "Влево", "По центру", "Вправо", "Размышления",
            )
            var requests = 0
            val actions = object : OverlayCapsule.Actions {
                override fun touched() {}
                override fun dragStart() {}
                override fun dragMove(dx: Float, dy: Float) {}
                override fun dragEnd(velocityX: Float) {}
                override fun place(anchor: CapsuleAnchor) {}
                override fun mark() {}
                override fun line() {}
                override fun pause() {}
                override fun stop() {}
                override fun back() {}
                override fun unlocks() {}
                override fun steer() { requests++ }
                override fun send() { fail("Never sends the draft by entering the field") }
                override fun inputDone() {}
            }
            val view = OverlayCapsule(instrumentation.targetContext, OverlayPalette.LIGHT, labels, actions) {}
            val input = view.input
            val node = input.createAccessibilityNodeInfo()
            assertEquals(Button::class.java.name, node.className.toString())
            assertEquals(hint, node.contentDescription.toString())
            assertFalse(node.isEditable)
            assertTrue(node.actionList.any { it.id == AccessibilityNodeInfo.ACTION_CLICK })
            assertFalse(node.actionList.any { it.id == AccessibilityNodeInfo.ACTION_SET_TEXT })
            node.recycle()
            // The test surface is not attached. An old action must not open a hidden window.
            assertFalse(input.performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null))
            assertEquals(0, requests)
            view.startEditing()
            val editor = input.createAccessibilityNodeInfo()
            assertEquals(EditText::class.java.name, editor.className.toString())
            assertTrue(editor.isEditable)
            editor.recycle()
            view.stopEditing()
            val restored = input.createAccessibilityNodeInfo()
            assertEquals(Button::class.java.name, restored.className.toString())
            assertEquals(hint, restored.contentDescription.toString())
            restored.recycle()
        }
    }
}
