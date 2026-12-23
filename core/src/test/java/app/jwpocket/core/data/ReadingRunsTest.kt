package app.jwpocket.core.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.TimeZone

/** The rules of reading runs, without a database. */
class ReadingRunsTest {

    private val utc = TimeZone.getTimeZone("UTC")

    private fun run(id: Long, name: String, color: Int, start: Long, end: Long?, showPrevious: Boolean = true) =
        ReadingRun(id, name, color, start, end, showPrevious)

    @Test
    fun aChapterCountsOnceAndKeepsItsFirstHearing() {
        val slovak = RunMark.merge(null, JAN_2_2025, "V")!!
        // Heard again in English: nothing changes.
        assertNull(RunMark.merge(slovak, MAR_10_2025, "E"))
        // Marked by hand, then really heard: it gets that date and language.
        val byHand = RunMark.merge(null, null, "E")!!
        assertEquals(RunMark(MAR_10_2025, "V"), RunMark.merge(byHand, MAR_10_2025, "V"))
        // Marked by hand again later: the date stays.
        assertNull(RunMark.merge(slovak, null, "E"))
    }

    @Test
    fun yearsCountEveryRunButEachChapterOnceAndNeverHandMarkedOnes() {
        val genesis1 = RunKey.of(1, 1)
        val genesis2 = RunKey.of(1, 2)
        val genesis3 = RunKey.of(1, 3)
        val state = RunsState(
            listOf(run(1, "2025", 3, JAN_2_2025, DEC_30_2025), run(2, "2026", 2, DEC_30_2025, null)),
            mapOf(
                1L to mapOf(genesis1 to RunMark(JAN_2_2025, "E"), genesis2 to RunMark(MAR_10_2025, "V"), genesis3 to RunMark(null, "E")),
                // Genesis 2 heard again in the new run, still in 2025; Genesis 1 in 2026.
                2L to mapOf(genesis2 to RunMark(DEC_31_2025, "E"), genesis1 to RunMark(JAN_3_2026, "V")),
            ),
        )
        assertEquals(listOf(2025, 2026), state.years(utc))
        assertEquals(setOf(genesis1, genesis2), state.yearHeard(2025, utc))
        assertEquals(setOf(genesis1), state.yearHeard(2026, utc))
        assertEquals(emptySet<Int>(), state.yearHeard(2024, utc))
        // Hand-marked chapters still count in their run.
        assertEquals(3, state.count(1))
        // The newest run first.
        assertEquals(listOf(2L, 1L), state.history(genesis1).map { it.first.id })
        assertEquals(1, state.heardSince(2, JAN_1_2026))
    }

    @Test
    fun theLastRunIsStripedOnlyWhenItAddsSomething() {
        val genesis1 = RunKey.of(1, 1)
        val partial = mapOf(1L to mapOf(genesis1 to RunMark(JAN_2_2025, "E")))
        val runs = listOf(run(1, "Run 1", 1, JAN_2_2025, DEC_30_2025), run(2, "2026", 2, DEC_30_2025, null))
        assertEquals(1L, RunsState(runs, partial).stripeRun?.id)
        // Turned off for the current run.
        assertNull(RunsState(listOf(runs[0], runs[1].copy(showPrevious = false)), partial).stripeRun)
        // After the whole Bible every chapter would be striped: nothing is.
        val whole = (1..RunsState.TOTAL_CHAPTERS).associate { it to RunMark(JAN_2_2025, "E") }
        assertNull(RunsState(runs, mapOf(1L to whole)).stripeRun)
        // The first run has nothing before it.
        assertNull(RunsState(runs.take(1).map { it.copy(endedAt = null) }, partial).stripeRun)
    }

    @Test
    fun aNewRunIsNamedAfterTheYearAndTakesAnUnusedColour() {
        assertEquals("2027", RunNames.default(2027, listOf("Run 1", "2026")))
        assertEquals("2026 (2)", RunNames.default(2026, listOf("Run 1", "2026")))
        assertEquals("2026 (3)", RunNames.default(2026, listOf("2026", "2026 (2)")))
        val state = RunsState(listOf(run(1, "a", 0, 1, 2), run(2, "b", 2, 2, null)), emptyMap())
        assertEquals(1, state.nextColor())
        assertEquals(2L, state.current?.id)
        assertEquals(1L, state.previous?.id)
    }

    @Test
    fun progressFromBeforeRunsBecomesTheFirstRun() {
        val marks = RunSeed.marks(
            listOf(
                RunSeed.Row("bible:E:1:1", "{}", MAR_10_2025),
                RunSeed.Row("bible:V:1:1", "{}", JAN_2_2025),
                RunSeed.Row("bible:E:1:2", "{}", 0),
                RunSeed.Row("bible:1:3", """{"naturalKey":"bible:S:1:3","title":"Genesis 3"}""", JAN_3_2026),
                RunSeed.Row("pub-x_E_1_VIDEO", "{}", JAN_2_2025),
                // Played partly, then marked by hand: the video's own duration was saved, so no date.
                RunSeed.Row("bible:E:1:4", """{"naturalKey":"bible:E:1:4","duration":312.5}""", MAR_10_2025, durationMs = 312_500),
                // Heard to the end: the player's duration.
                RunSeed.Row("bible:E:1:5", """{"naturalKey":"bible:E:1:5","duration":312.5}""", MAR_10_2025, durationMs = 312_480),
            )
        )
        assertEquals(
            listOf(
                RunSeed.Mark(1, 1, JAN_2_2025, "V"), RunSeed.Mark(1, 2, null, "E"), RunSeed.Mark(1, 3, JAN_3_2026, "S"),
                RunSeed.Mark(1, 4, null, "E"), RunSeed.Mark(1, 5, MAR_10_2025, "E"),
            ),
            marks,
        )
        assertEquals("2025", RunSeed.name(marks, utc, "My first run"))
        assertEquals(JAN_2_2025, RunSeed.startedAt(marks, now = 5))
        val byHand = listOf(RunSeed.Mark(1, 2, null, "E"))
        assertEquals("My first run", RunSeed.name(byHand, utc, "My first run"))
        assertEquals(5L, RunSeed.startedAt(byHand, now = 5))
    }

    private companion object {
        const val JAN_2_2025 = 1735776000000L
        const val MAR_10_2025 = 1741564800000L
        const val DEC_30_2025 = 1767052800000L
        const val DEC_31_2025 = 1767139200000L
        const val JAN_1_2026 = 1767225600000L
        const val JAN_3_2026 = 1767398400000L
    }
}
