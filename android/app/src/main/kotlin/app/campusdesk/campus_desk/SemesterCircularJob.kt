package app.campusdesk.campus_desk

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.text.Html
import java.io.BufferedReader
import java.net.URI
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.Future
import javax.net.ssl.HttpsURLConnection

internal object SemesterCirculars {
    const val action = "app.campusdesk.OPEN_SEMESTER_CIRCULAR"
    private const val feed = "https://erp.aktu.ac.in/Webpages/Public/Circular/frmCircularForWebsite.aspx"
    private const val channel = "semester_circulars"
    private const val periodicJob = 2113
    private const val initialJob = 2114
    private const val notificationId = 2115
    private const val dayMs = 86_400_000L
    private val cells = Regex("""<td\b[^>]*>(.*?)</td>""", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
    private val href = Regex("""\bhref\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)

    private fun settings(context: Context) = context.getSharedPreferences("semester_circulars", Context.MODE_PRIVATE)
    private fun scheduler(context: Context) = context.getSystemService(JobScheduler::class.java)
    private fun notifications(context: Context) = context.getSystemService(NotificationManager::class.java)

    fun config(context: Context): Map<String, Any> {
        val saved = settings(context)
        val enabled = saved.getBoolean("enabled", false)
        return mapOf(
            "enabled" to enabled,
            "semester" to saved.getInt("semester", 1),
            "branch" to (saved.getString("branch", "all") ?: "all"),
            "available" to (!enabled || canNotify(context)),
            "lastChecked" to saved.getLong("lastChecked", 0L),
        )
    }

    private fun canNotify(context: Context): Boolean {
        val manager = notifications(context)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(channel, "Semester circulars", NotificationManager.IMPORTANCE_DEFAULT),
            )
            if (manager.getNotificationChannel(channel).importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        return !CircularAlarms.permissionNeeded(context) && manager.areNotificationsEnabled()
    }

    @Synchronized
    fun configure(context: Context, enabled: Boolean, semester: Int, branch: String): Boolean {
        require(semester in 1..8 && CircularAudience.validBranch(branch))
        val prefs = settings(context)
        val jobs = scheduler(context)
        if (!enabled) {
            prefs.edit().putBoolean("enabled", false).remove("seen").remove("lastChecked").apply()
            jobs.cancel(periodicJob)
            jobs.cancel(initialJob)
            notifications(context).cancel(notificationId)
            return true
        }
        if (!canNotify(context)) return false
        val reset = !prefs.getBoolean("enabled", false) ||
            prefs.getInt("semester", 0) != semester || prefs.getString("branch", null) != branch
        val component = ComponentName(context, SemesterCircularJob::class.java)
        val periodic = JobInfo.Builder(periodicJob, component)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(4 * 60 * 60 * 1000L)
            .setPersisted(true)
            .build()
        if (jobs.schedule(periodic) != JobScheduler.RESULT_SUCCESS) return false
        val edit = prefs.edit().putBoolean("enabled", true).putInt("semester", semester).putString("branch", branch)
        if (reset) {
            edit.remove("seen").remove("lastChecked").putLong("generation", System.currentTimeMillis())
            notifications(context).cancel(notificationId)
        }
        edit.apply()
        if (reset || !prefs.contains("seen")) {
            jobs.schedule(
                JobInfo.Builder(initialJob, component)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .build(),
            )
        }
        return true
    }

    private data class Notice(val title: String, val department: String, val date: String, val url: String)

    fun safeDocument(value: String): String? = runCatching {
        val uri = URI(feed).resolve(value).normalize()
        val official = (uri.host == "erp.aktu.ac.in" && uri.scheme == "https") ||
            (uri.host == "fms.aktu.ac.in" && uri.scheme in setOf("https", "http"))
        require(official && uri.rawUserInfo == null && uri.port == -1 && uri.query == null && uri.fragment == null)
        require(uri.rawPath.matches(Regex("""/Resources/Attachments/Circular/[A-Za-z0-9._-]+\.pdf""", RegexOption.IGNORE_CASE)))
        uri.toASCIIString()
    }.getOrNull()

    private fun readRows(reader: BufferedReader): List<Notice> {
        val result = mutableListOf<Notice>()
        val row = StringBuilder()
        val dateParser = SimpleDateFormat("dd-MMM-yyyy", Locale.ENGLISH).apply { isLenient = false }
        val now = System.currentTimeMillis()
        var table = false
        var rows = 0
        var consumed = 0
        for (line in reader.lineSequence()) {
            if (Thread.currentThread().isInterrupted) throw InterruptedException()
            consumed += line.length
            if (consumed > if (table) 2_000_000 else 8_000_000) break
            if (!table) {
                table = line.contains("id=\"tbList\"")
                if (table) consumed = 0
                continue
            }
            if (line.contains("</table>", ignoreCase = true)) break
            if (line.contains("<tr", ignoreCase = true)) row.clear()
            if (row.length > 20_000) continue
            row.append(line).append('\n')
            if (!line.contains("</tr>", ignoreCase = true)) continue
            val fields = cells.findAll(row).map { it.groupValues[1] }.toList()
            if (fields.size < 5) continue
            if (++rows > 150) break
            fun plain(value: String) =
                Html.fromHtml(value, Html.FROM_HTML_MODE_LEGACY).toString().replace(Regex("[\\s\\u00A0]+"), " ").trim()
            val title = plain(fields[2])
            val date = plain(fields[3])
            if (!date.matches(Regex("""\d{2}-[A-Za-z]{3}-\d{4}"""))) continue
            val published = runCatching { dateParser.parse(date)?.time }.getOrNull() ?: continue
            if (published < now - 21 * dayMs || published > now + dayMs) continue
            val url = href.find(fields[4])?.groupValues?.get(1)?.let(::safeDocument) ?: continue
            if (title.isNotEmpty() && title.length <= 1000) result.add(Notice(title, plain(fields[1]), date, url))
        }
        check(table && rows > 0) { "The AKTU list could not be read." }
        return result
    }

    private fun load(): List<Notice> {
        val connection = URL(feed).openConnection() as HttpsURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 15000
            connection.readTimeout = 15000
            connection.setRequestProperty("Accept", "text/html")
            connection.setRequestProperty("Cookie", "AspxAutoDetectCookieSupport=1")
            check(connection.responseCode == 200)
            return connection.inputStream.bufferedReader().use(::readRows)
        } finally {
            connection.disconnect()
        }
    }

    fun check(context: Context) {
        val prefs = settings(context)
        if (!prefs.getBoolean("enabled", false) || !canNotify(context)) return
        val generation = prefs.getLong("generation", 0L)
        val semester = prefs.getInt("semester", 1)
        val branch = prefs.getString("branch", "all") ?: "all"
        val notices = load().filter { CircularAudience.matches(it.title, semester, branch) }
        synchronized(this) {
            if (!prefs.getBoolean("enabled", false) || prefs.getLong("generation", 0L) != generation ||
                Thread.currentThread().isInterrupted || !canNotify(context)) return
            val seen = prefs.getStringSet("seen", null)?.toSet()
            val fresh = notices.distinctBy { it.url }.filter { seen != null && it.url !in seen }
            if (fresh.isNotEmpty()) deliver(context, fresh.first(), fresh.size, semester)
            // Keep recently removed links so a temporary feed change does not replay them.
            val recent = (notices.map { it.url } + (seen ?: emptySet())).distinct().take(400)
            prefs.edit().putStringSet("seen", recent.toSet())
                .putLong("lastChecked", System.currentTimeMillis()).apply()
        }
    }

    private fun deliver(context: Context, notice: Notice, count: Int, semester: Int) {
        val launch = Intent(context, MainActivity::class.java)
            .setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("url", notice.url)
            .putExtra("title", notice.title)
            .putExtra("department", notice.department)
            .putExtra("date", notice.date)
        val open = PendingIntent.getActivity(context, notificationId, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val deadline = CircularAudience.deadline(notice.title)
        val detail = if (count == 1) "B.Tech semester $semester · Tap to read the official PDF"
            else "$count new B.Tech semester $semester circulars · Tap to read the latest"
        val expanded = if (deadline != null) "Deadline stated in the notice title: $deadline\n$detail" else detail
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel)
            else Notification.Builder(context)
        val notification = builder.setSmallIcon(R.drawable.ic_circular_reminder)
            .setContentTitle(notice.title)
            .setContentText(if (deadline != null) "Deadline: $deadline" else detail)
            .setStyle(Notification.BigTextStyle().bigText(expanded))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .build()
        notifications(context).notify(notificationId, notification)
    }
}

class SemesterCircularJob : JobService() {
    private val executor = Executors.newSingleThreadExecutor()
    private val active = mutableMapOf<Int, Pair<JobParameters, Future<*>>>()

    override fun onStartJob(params: JobParameters): Boolean {
        val work = executor.submit {
            val retry = runCatching { SemesterCirculars.check(applicationContext) }.isFailure
            Handler(mainLooper).post {
                if (active[params.jobId]?.first === params) {
                    active.remove(params.jobId)
                    jobFinished(params, retry)
                }
            }
        }
        active[params.jobId] = params to work
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (active[params.jobId]?.first === params) active.remove(params.jobId)?.second?.cancel(true)
        return true
    }

    override fun onDestroy() {
        active.clear()
        executor.shutdownNow()
        super.onDestroy()
    }
}
