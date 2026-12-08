package app.campusdesk.campus_desk

import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

internal object CircularAudience {
    private val btech = Regex("""\bB\.?\s*Tech\.?(?=\W|$)""", RegexOption.IGNORE_CASE)
    private val otherDegree = Regex(
        """\b(?:M\.?\s*Tech|[BDM]\.?\s*Pharm|B\.?\s*Arch|B\.?\s*Sc|MBA|MCA|BBA|BCA|BHMCT|BFAD|BFA|MAM)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val term = Regex(
        """\b(0?[1-8](?:st|nd|rd|th)?|first|second|third|fourth|fifth|sixth|seventh|eighth)(?=\s*(?:(?:,|&|and)\s*0?[1-8](?:st|nd|rd|th)?\s*)*(?:semester|sem\.?\b))""",
        RegexOption.IGNORE_CASE,
    )
    private val ordinals = listOf("first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth")
    private val branches = mapOf(
        "CSE" to Regex("""(?i:Computer Science (?:and|&) Engineering)(?!\s*[-(])|\bCSE\b(?!\s*[-(])"""),
        "CSIT" to Regex("""(?i:Computer Science (?:and|&) Information Technology)|\bCSIT\b"""),
        "IT" to Regex("""(?i:(?<!and )(?<!& )Information Technology)|\bIT\b"""),
        "ECE" to Regex("""(?i:Electronics (?:and|&) Communication Engineering)|\bECE\b"""),
        "EEE" to Regex("""(?i:Electrical (?:and|&) Electronics Engineering)|\bEEE\b"""),
        "ME" to Regex("""(?i:Mechanical Engineering)|\bME\b"""),
        "CE" to Regex("""(?i:Civil Engineering)|\bCE\b"""),
        "AIML" to Regex("""(?i:Artificial Intelligence (?:and|&) Machine Learning)|\b(?:AIML|AI[ &/-]+ML)\b"""),
        "DS" to Regex("""(?i:\bData Science\b)|\bDS\b"""),
    )
    private val generalNotice = Regex(
        """\b(?:result|results|registration|examinations?|exam(?:ination)? schedule|date sheet|admit cards?)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val narrowAudience = Regex(
        """\b(?:branch(?:es)?|speciali[sz]ations?|stream(?:s)?|discipline|electives?|students of|regular\s*(?:only|students)|carry[\s-]?over|back[\s-]?paper|lateral entry|for\s+(?!the\s+(?:session|academic year|odd semester|even semester)\b|session\b|all\b|academic year\b|B\.?\s*Tech\b)|(?:AI|VLSI|IoT|cybersecurity|textile|electrical|electronics|chemical|biotechnology|aerospace))\b""",
        RegexOption.IGNORE_CASE,
    )
    private val explicitDeadline = Regex(
        """\b(?:last date(?:\s+to\s+[a-z]+)?|deadline|apply by|submit by)(?:\s+(?:is|on))?\s*[:–-]?\s*(\d{1,2}[-/]\d{1,2}[-/]\d{4})(?!\d)""",
        RegexOption.IGNORE_CASE,
    )

    fun validBranch(branch: String) = branch == "all" || branches.containsKey(branch)

    fun matches(title: String, semester: Int, branch: String): Boolean {
        if (!btech.containsMatchIn(title) || otherDegree.containsMatchIn(title)) return false
        val semesters = term.findAll(title).map { match ->
            val value = match.groupValues[1].lowercase(Locale.ROOT)
            val ordinal = ordinals.indexOf(value)
            if (ordinal >= 0) ordinal + 1 else value.takeWhile { it.isDigit() }.toInt()
        }.toSet()
        if (semester !in semesters) return false
        val named = branches.filterValues { it.containsMatchIn(title) }.keys
        if (named.isNotEmpty()) return branch in named
        return generalNotice.containsMatchIn(title) && !narrowAudience.containsMatchIn(title)
    }

    fun deadline(title: String): String? {
        val value = explicitDeadline.find(title)?.groupValues?.get(1) ?: return null
        val parser = SimpleDateFormat("d-M-yyyy", Locale.ENGLISH).apply {
            isLenient = false
            timeZone = TimeZone.getTimeZone("UTC")
        }
        val date = runCatching { parser.parse(value.replace('/', '-')) }.getOrNull() ?: return null
        return SimpleDateFormat("d MMM yyyy", Locale.ENGLISH).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(date)
    }
}
