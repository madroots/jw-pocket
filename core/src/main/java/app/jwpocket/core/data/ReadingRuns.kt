package app.jwpocket.core.data

import app.jwpocket.core.data.db.RunEntity
import app.jwpocket.core.data.db.RunWithChapter
import app.jwpocket.core.model.Video
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.TimeZone

/** A chapter's place in the Bible, whatever the language: book * 1000 + chapter. */
object RunKey {
    fun of(book: Int, chapter: Int): Int = book * 1000 + chapter
}

/** [BibleChapter]'s place, the same in every language. */
val BibleChapter.key: Int get() = RunKey.of(book, chapter)

/** A Bible chapter's video: its language, book and chapter (from "bible:<language>:<book>:<chapter>"). */
data class ChapterRef(val language: String, val book: Int, val chapter: Int) {
    val key: Int get() = RunKey.of(book, chapter)

    companion object {
        fun of(video: Video): ChapterRef? = if (video.isBible) of(video.id) else null

        fun of(videoId: String): ChapterRef? {
            if (!videoId.startsWith(Video.BIBLE_PREFIX)) return null
            val parts = videoId.removePrefix(Video.BIBLE_PREFIX).split(':')
            if (parts.size != 3) return null
            val book = parts[1].toIntOrNull() ?: return null
            val chapter = parts[2].toIntOrNull() ?: return null
            return ChapterRef(parts[0], book, chapter)
        }
    }
}

/** The six colours a run can have: JW Library's highlight colours, so runs and highlights feel like one family. */
object RunColors {
    /** ARGB: yellow, green, blue, pink, orange, purple. */
    val argb: List<Long> = listOf(0xFFFAD929, 0xFF81BD4F, 0xFF5EB4EF, 0xFFDB5D8D, 0xFFFF862E, 0xFF7B57A7)
    const val COUNT = 6
    /** The first run's colour (made by the app, or from progress heard before runs existed). */
    const val FIRST = 2

    fun valid(index: Int): Int = if (index in 0 until COUNT) index else FIRST
}

data class ReadingRun(
    val id: Long,
    val name: String,
    val color: Int,
    val startedAt: Long,
    val endedAt: Long?,
) {
    val isCurrent: Boolean get() = endedAt == null
}

/** When a chapter was heard in a run ([heardAt] null = marked by hand) and in which language. */
data class RunMark(val heardAt: Long?, val language: String) {
    companion object {
        /**
         * What to keep when a chapter is heard (again) in a run: the first time counts,
         * whatever the language. A chapter marked by hand gets the date of a real hearing.
         * Null = nothing changes.
         */
        fun merge(old: RunMark?, heardAt: Long?, language: String): RunMark? = when {
            old == null -> RunMark(heardAt, language)
            old.heardAt == null && heardAt != null -> RunMark(heardAt, language)
            else -> null
        }
    }
}

/** Every run and what was heard in each: the Bible tab, the Runs sheet and the chapter info read it. */
class RunsState(runs: List<ReadingRun>, private val marks: Map<Long, Map<Int, RunMark>>) {

    /** Oldest first. */
    val runs: List<ReadingRun> = runs.sortedWith(compareBy<ReadingRun>({ it.startedAt }, { it.id }))

    /** The run chapters count toward now; null before the first chapter is ever heard. */
    val current: ReadingRun? = this.runs.lastOrNull { it.isCurrent }

    /** Ended runs, newest first. */
    val past: List<ReadingRun> get() = runs.filter { !it.isCurrent }.reversed()

    fun marks(runId: Long): Map<Int, RunMark> = marks[runId].orEmpty()

    /** Chapters heard in the current run. */
    val currentHeard: Set<Int> = current?.let { marks(it.id).keys }.orEmpty()

    fun count(runId: Long): Int = marks[runId]?.size ?: 0

    fun isComplete(runId: Long): Boolean = count(runId) >= TOTAL_CHAPTERS

    /** When the last dated chapter of [runId] was heard; null if none has a date. */
    fun lastHeardAt(runId: Long): Long? = marks(runId).values.mapNotNull { it.heardAt }.maxOrNull()

    /** Chapters heard (with a date) in [runId] since [sinceMs]. */
    fun heardSince(runId: Long, sinceMs: Long): Int = marks(runId).values.count { (it.heardAt ?: Long.MIN_VALUE) >= sinceMs }

    /** Calendar years with a chapter heard (with a date) in any run, oldest first. */
    fun years(zone: TimeZone): List<Int> {
        val calendar = GregorianCalendar(zone)
        return marks.values.flatMap { it.values }.mapNotNullTo(HashSet()) { mark -> mark.heardAt?.let { yearOf(it, calendar) } }.sorted()
    }

    /** Days of calendar [year] on which a chapter was heard (with a date), in any run. */
    fun yearDays(year: Int, zone: TimeZone): Int {
        val calendar = GregorianCalendar(zone)
        val days = HashSet<Int>()
        marks.values.forEach { run ->
            run.values.forEach { mark ->
                if (mark.heardAt != null && yearOf(mark.heardAt, calendar) == year) days += calendar.get(Calendar.DAY_OF_YEAR)
            }
        }
        return days.size
    }

    /** Chapters heard in calendar [year] in any run, each once. Chapters marked by hand have no date and aren't in any year. */
    fun yearHeard(year: Int, zone: TimeZone): Set<Int> {
        val calendar = GregorianCalendar(zone)
        val keys = HashSet<Int>()
        marks.values.forEach { run -> run.forEach { (key, mark) -> if (mark.heardAt != null && yearOf(mark.heardAt, calendar) == year) keys += key } }
        return keys
    }

    /** Every run [key] was heard in, newest run first, with when and in which language. */
    fun history(key: Int): List<Pair<ReadingRun, RunMark>> =
        runs.reversed().mapNotNull { run -> marks(run.id)[key]?.let { run to it } }

    /** The colour a new run gets: the first one no run uses yet. */
    fun nextColor(): Int = (0 until RunColors.COUNT).firstOrNull { c -> runs.none { it.color == c } } ?: 0

    fun defaultName(year: Int): String = RunNames.default(year, runs.map { it.name })

    companion object {
        /** Chapters in the Bible, Genesis 1 to Revelation 22. */
        const val TOTAL_CHAPTERS = 1189

        val EMPTY = RunsState(emptyList(), emptyMap())

        fun of(rows: List<RunWithChapter>): RunsState {
            val runs = LinkedHashMap<Long, RunEntity>()
            val marks = HashMap<Long, HashMap<Int, RunMark>>()
            rows.forEach { row ->
                runs.getOrPut(row.run.id) { row.run }
                if (row.book != null && row.chapter != null) {
                    marks.getOrPut(row.run.id) { HashMap() }[RunKey.of(row.book, row.chapter)] = RunMark(row.heardAt, row.language.orEmpty())
                }
            }
            return RunsState(runs.values.map { it.toRun() }, marks)
        }

        fun yearOf(ms: Long, zone: TimeZone): Int = yearOf(ms, GregorianCalendar(zone))

        private fun yearOf(ms: Long, calendar: Calendar): Int {
            calendar.timeInMillis = ms
            return calendar.get(Calendar.YEAR)
        }
    }
}

internal fun RunEntity.toRun() = ReadingRun(id, name, RunColors.valid(color), startedAt, endedAt)

object RunNames {
    /** Names are short: they sit next to counts and in the look-back bar. */
    const val MAX_LENGTH = 24

    /** "2027", or "2027 (2)" when a run already has that name. */
    fun default(year: Int, existing: Collection<String>): String {
        val base = year.toString()
        if (base !in existing) return base
        var n = 2
        while ("$base ($n)" in existing) n++
        return "$base ($n)"
    }
}

/**
 * Reading runs from the progress saved before runs existed (database version 1):
 * every heard Bible chapter, once whatever the language, with the earliest date it
 * was heard. Chapters marked by hand without ever being played were saved without a
 * time (0) and stay undated. One played partly and then marked by hand kept the time
 * it was played: it gets that date (version 1 can't tell it from a real hearing, and
 * it was mostly heard that day).
 */
internal object RunSeed {
    class Row(val videoId: String, val videoJson: String, val updatedAt: Long)
    data class Mark(val book: Int, val chapter: Int, val heardAt: Long?, val language: String)

    /** [rows]: the finished rows of the progress table. */
    fun marks(rows: List<Row>): List<Mark> {
        val all = rows.mapNotNull { row ->
            val ref = ref(row) ?: return@mapNotNull null
            Mark(ref.book, ref.chapter, row.updatedAt.takeIf { it > 0 }, ref.language)
        }
        return all.groupBy { RunKey.of(it.book, it.chapter) }.toSortedMap().map { (_, marks) ->
            marks.filter { it.heardAt != null }.minByOrNull { it.heardAt!! } ?: marks.minBy { it.language }
        }
    }

    /** Named after the year of the oldest date; [fallback] ("My first cycle") when nothing has a date. */
    fun name(marks: List<Mark>, zone: TimeZone, fallback: String): String =
        marks.mapNotNull { it.heardAt }.minOrNull()?.let { RunsState.yearOf(it, zone).toString() } ?: fallback

    /** Started when the oldest chapter was heard; without dates, now. */
    fun startedAt(marks: List<Mark>, now: Long): Long = marks.mapNotNull { it.heardAt }.minOrNull() ?: now

    /**
     * A row's chapter. 1.12.0 saved chapters under "bible:<book>:<chapter>" without the
     * language (ProgressRepository moves them back once the database is open); their
     * language is in the saved video.
     */
    private fun ref(row: Row): ChapterRef? {
        ChapterRef.of(row.videoId)?.let { return it }
        if (!row.videoId.startsWith(Video.BIBLE_PREFIX)) return null
        val parts = row.videoId.removePrefix(Video.BIBLE_PREFIX).split(':')
        if (parts.size != 2) return null
        val book = parts[0].toIntOrNull() ?: return null
        val chapter = parts[1].toIntOrNull() ?: return null
        val language = row.videoJson.toVideo()?.let { ChapterRef.of(it.id)?.language }.orEmpty()
        return ChapterRef(language, book, chapter)
    }
}
