package app.jwpocket.baselineprofile

import androidx.benchmark.macro.MacrobenchmarkScope
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.StaleObjectException
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import java.util.regex.Pattern

/**
 * The phone app driven like a person would: the same steps make the baseline
 * profile and are measured by the benchmarks. A fresh install speaks the
 * device language (English on the emulator).
 */
internal const val PACKAGE = "app.jwpocket"
private const val WAIT_MS = 30_000L
private const val SETTLE_MS = 1_000L

/** Cold start up to Home with its rows. */
internal fun MacrobenchmarkScope.startToHome() {
    pressHome()
    startActivityAndWait()
    tab("Home")
    device.wait(Until.hasObject(By.text("Latest")), WAIT_MS)
    device.waitForIdle()
}

/** The tab bar button with [label], waited for. */
internal fun MacrobenchmarkScope.tab(label: String): UiObject2 =
    device.wait(Until.findObject(By.text(label)), WAIT_MS) ?: error("No \"$label\" tab")

internal fun MacrobenchmarkScope.openTab(label: String) {
    click(By.text(label), "\"$label\" tab")
    device.waitForIdle()
    // The tab bar's jelly and the screen's fade take about half a second; keep them in the measurement.
    Thread.sleep(SETTLE_MS)
}

/** Bible tab with its books loaded (the first visit downloads the chapter list). */
internal fun MacrobenchmarkScope.openBible() {
    openTab("Bible")
    device.wait(Until.hasObject(By.text("Genesis")), WAIT_MS) ?: error("Bible books didn't load")
    device.waitForIdle()
}

/** Flings the screen's main list to the end and back, [times] times. */
internal fun MacrobenchmarkScope.flingMainList(times: Int = 2) {
    // Found again before each fling: Compose replaces the node as the list scrolls or its rows load.
    fun fling(direction: Direction) {
        repeat(3) { attempt ->
            val list = device.wait(Until.findObject(By.scrollable(true)), WAIT_MS) ?: error("Nothing scrollable")
            try {
                // Keep clear of the tab bar and mini player at the bottom.
                list.setGestureMargins(0, device.displayHeight / 8, 0, device.displayHeight / 4)
                list.fling(direction)
                return
            } catch (e: StaleObjectException) {
                if (attempt == 2) throw e
            }
        }
    }
    repeat(times) {
        fling(Direction.DOWN)
        Thread.sleep(SETTLE_MS)
        fling(Direction.UP)
        Thread.sleep(SETTLE_MS)
    }
}

/** Clicks what [selector] finds, finding it again if Compose replaced the node meanwhile. */
internal fun MacrobenchmarkScope.click(selector: BySelector, what: String) {
    repeat(3) { attempt ->
        val target = device.wait(Until.findObject(selector), WAIT_MS) ?: error("No $what")
        try {
            target.click()
            return
        } catch (e: StaleObjectException) {
            if (attempt == 2) throw e
        }
    }
}

/** Starts or continues the Bible from the card at the top, then shrinks the player to the mini player. */
internal fun MacrobenchmarkScope.listenToBible() {
    click(By.text(Pattern.compile("(START|CONTINUE) LISTENING", Pattern.CASE_INSENSITIVE)), "listen card")
    device.wait(Until.hasObject(By.text("NOW PLAYING")), WAIT_MS)
    Thread.sleep(2_000)
    device.pressBack()
    device.waitForIdle()
}

/** Everything a person touches in the first minute: the profile is made from this. */
internal fun MacrobenchmarkScope.fullJourney() {
    startToHome()
    flingMainList(1)
    openBible()
    flingMainList(1)
    click(By.text("Genesis"), "Genesis")
    device.wait(Until.hasObject(By.text("Genesis 1")), WAIT_MS)
    device.waitForIdle()
    device.pressBack()
    device.waitForIdle()
    listenToBible()
    openTab("Browse")
    flingMainList(1)
    openTab("Search")
    openTab("Library")
    openTab("Home")
    // The video player too, from the big Play button at the top of Home (when it's in view).
    repeat(3) { device.findObject(By.scrollable(true))?.runCatching { fling(Direction.UP) } }
    device.wait(Until.findObject(By.text("Play")), 5_000)?.let { play ->
        runCatching { play.click() }
        device.wait(Until.hasObject(By.text("NOW PLAYING")), WAIT_MS)
        Thread.sleep(3_000)
        device.pressBack()
        device.waitForIdle()
    }
}
