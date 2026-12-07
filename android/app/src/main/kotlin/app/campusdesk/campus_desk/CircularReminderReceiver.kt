package app.campusdesk.campus_desk

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.text.DateFormat
import java.util.Date

internal object CircularAlarms {
    const val reminderExtra = "app.campusdesk.circularReminder"
    const val permissionRequest = 2108
    private const val channel = "circular_deadlines"
    private const val alert = "app.campusdesk.CIRCULAR_DEADLINE"

    private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)
    private fun notifications(context: Context) = context.getSystemService(NotificationManager::class.java)
    private fun store(context: Context) = context.getSharedPreferences("circular_deadlines", Context.MODE_PRIVATE)
    private fun route(id: String) = Uri.parse("campusdesk-reminder://circular/$id")

    private fun pending(context: Context, id: String): PendingIntent = PendingIntent.getBroadcast(
        context, 0,
        Intent(context, CircularReminderReceiver::class.java).setAction(alert).setData(route(id)),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    fun permissionNeeded(context: Context): Boolean =
        Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED

    fun schedule(context: Context, id: String, title: String, due: Long, at: Long): Boolean {
        require(id.matches(Regex("[0-9]{1,20}")) && title.isNotBlank() && due >= at)
        if (at <= System.currentTimeMillis() || !enabled(context)) return false
        val data = JSONObject().put("title", title).put("due", due).put("at", at)
        store(context).edit().putString(id, data.toString()).apply()
        try {
            alarms(context).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(context, id))
        } catch (error: Exception) {
            cancel(context, id)
            throw error
        }
        return true
    }

    fun cancel(context: Context, id: String) {
        alarms(context).cancel(pending(context, id))
        notifications(context).cancel(id, 1)
        store(context).edit().remove(id).apply()
    }

    private fun enabled(context: Context): Boolean {
        val manager = notifications(context)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(channel, "Circular reminders", NotificationManager.IMPORTANCE_DEFAULT),
            )
            if (manager.getNotificationChannel(channel).importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        return !permissionNeeded(context) && manager.areNotificationsEnabled()
    }

    fun restore(context: Context) {
        for ((id, value) in store(context).all) {
            val data = runCatching { JSONObject(value as String) }.getOrNull() ?: continue
            val at = data.optLong("at")
            if (at > System.currentTimeMillis()) {
                alarms(context).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(context, id))
            } else {
                cancel(context, id)
            }
        }
    }

    fun deliver(context: Context, intent: Intent) {
        if (intent.action != alert) return
        val id = intent.data?.lastPathSegment ?: return
        val saved = store(context).getString(id, null) ?: return
        val data = runCatching { JSONObject(saved) }.getOrNull() ?: return
        if (data.optLong("at") > System.currentTimeMillis()) return
        store(context).edit().remove(id).apply()
        if (!enabled(context)) return
        val launch = Intent(context, MainActivity::class.java)
            .setAction("app.campusdesk.OPEN_CIRCULAR.$id")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(reminderExtra, id)
        val open = PendingIntent.getActivity(context, 0, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val due = DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT)
            .format(Date(data.getLong("due")))
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel)
            else Notification.Builder(context)
        val notification = builder
            .setSmallIcon(R.drawable.ic_circular_reminder)
            .setContentTitle(data.getString("title"))
            .setContentText("Deadline: $due")
            .setContentIntent(open)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .build()
        notifications(context).notify(id, 1, notification)
    }
}

class CircularReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) CircularAlarms.restore(context)
        else CircularAlarms.deliver(context, intent)
    }
}
