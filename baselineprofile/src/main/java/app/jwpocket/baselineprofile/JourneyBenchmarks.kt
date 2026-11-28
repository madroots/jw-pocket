package app.jwpocket.baselineprofile

import androidx.benchmark.macro.BaselineProfileMode
import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.ExperimentalMetricApi
import androidx.benchmark.macro.FrameTimingMetric
import androidx.benchmark.macro.MacrobenchmarkScope
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.StartupTimingMetric
import androidx.benchmark.macro.TraceSectionMetric
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Startup time and frame times of what people do most. The instrumentation
 * argument "compilation" picks how the app's code is prepared:
 * "none" (as without a baseline profile) or "profile" (with it).
 */
@RunWith(AndroidJUnit4::class)
class JourneyBenchmarks {

    @get:Rule
    val rule = MacrobenchmarkRule()

    private val compilation: CompilationMode =
        when (InstrumentationRegistry.getArguments().getString("compilation")) {
            "profile" -> CompilationMode.Partial(BaselineProfileMode.Require)
            else -> CompilationMode.None()
        }

    @Test
    fun startup() = rule.measureRepeated(
        packageName = PACKAGE, metrics = listOf(StartupTimingMetric()), compilationMode = compilation,
        startupMode = StartupMode.COLD, iterations = ITERATIONS,
    ) { startToHome() }

    /** The first taps after a fresh start: Bible, Library, Browse (the jelly tab bar and each screen's first build). */
    @Test
    fun firstTabTaps() = frames(setup = { freshStart() }) {
        openTab("Bible")
        openTab("Library")
        openTab("Browse")
    }

    @Test
    fun bibleScroll() = frames(setup = { freshStart(); openBible() }) { flingMainList() }

    /** The same while a chapter plays (the mini player and position updates run meanwhile). */
    @Test
    fun bibleScrollWhilePlaying() = frames(setup = { freshStart(); openBible(); listenToBible() }) { flingMainList() }

    @Test
    fun homeScroll() = frames(setup = { freshStart() }) { flingMainList() }

    /**
     * The Bible tab left open for 10 s while a chapter plays, nothing touched:
     * how much work the app's main thread does per second (screens rebuilt for
     * position updates show up here, apart from the drawing itself).
     */
    @OptIn(ExperimentalMetricApi::class)
    @Test
    fun bibleIdleWhilePlaying() = rule.measureRepeated(
        packageName = PACKAGE,
        // "Choreographer#doFrame 123456": each frame's main-thread work (the number is the frame's vsync id).
        metrics = listOf(FrameTimingMetric(), TraceSectionMetric("Choreographer#doFrame%", TraceSectionMetric.Mode.Sum)),
        compilationMode = compilation, startupMode = null, iterations = ITERATIONS,
        setupBlock = { freshStart(); openBible(); listenToBible() },
    ) { Thread.sleep(10_000) }

    /** Frame times of [measure] only; [setup] isn't measured. Each iteration starts a new app process in [setup]. */
    private fun frames(setup: MacrobenchmarkScope.() -> Unit, measure: MacrobenchmarkScope.() -> Unit) = rule.measureRepeated(
        packageName = PACKAGE, metrics = listOf(FrameTimingMetric()), compilationMode = compilation,
        startupMode = null, iterations = ITERATIONS, setupBlock = setup, measureBlock = measure,
    )

    private fun MacrobenchmarkScope.freshStart() {
        killProcess()
        startToHome()
    }

    private companion object {
        const val ITERATIONS = 8
    }
}
