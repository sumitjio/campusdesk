package app.campusdesk.campus_desk

import android.Manifest
import android.content.ClipData
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Bundle
import android.os.ParcelFileDescriptor
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val pdfWorker = Executors.newSingleThreadExecutor()
    private var reminderChannel: MethodChannel? = null
    private var openedReminder: String? = null
    private var openedSemesterCircular: Map<String, String>? = null
    private var permissionResult: ((Boolean) -> Unit)? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        readReminder(intent)
        readSemesterCircular(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readReminder(intent)
        readSemesterCircular(intent)
    }

    private fun readReminder(intent: Intent?) {
        val id = intent?.getStringExtra(CircularAlarms.reminderExtra) ?: return
        intent.removeExtra(CircularAlarms.reminderExtra)
        openedReminder = id
        reminderChannel?.invokeMethod("opened", null)
    }

    private fun readSemesterCircular(intent: Intent?) {
        if (intent?.action != SemesterCirculars.action) return
        val url = intent.getStringExtra("url")?.let(SemesterCirculars::safeDocument) ?: return
        val title = intent.getStringExtra("title")?.take(1000)?.takeIf { it.isNotBlank() } ?: return
        openedSemesterCircular = mapOf(
            "url" to url,
            "title" to title,
            "department" to intent.getStringExtra("department").orEmpty().take(120),
            "date" to intent.getStringExtra("date").orEmpty().take(20),
        )
        intent.action = null
        reminderChannel?.invokeMethod("semesterOpened", null)
    }

    private fun withNotificationPermission(complete: (Boolean) -> Unit) {
        if (permissionResult != null) {
            complete(false)
        } else if (CircularAlarms.permissionNeeded(this)) {
            permissionResult = complete
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), CircularAlarms.permissionRequest)
        } else {
            complete(true)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        reminderChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.campusdesk/reminders")
        reminderChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeOpened" -> {
                    result.success(openedReminder)
                    openedReminder = null
                }
                "takeSemesterCircular" -> {
                    result.success(openedSemesterCircular)
                    openedSemesterCircular = null
                }
                "semesterConfig" -> result.success(SemesterCirculars.config(this))
                "setSemesterConfig" -> {
                    val enabled = call.argument<Boolean>("enabled") == true
                    val complete: (Boolean) -> Unit = { allowed ->
                        try {
                            result.success(allowed && SemesterCirculars.configure(
                                this,
                                enabled,
                                requireNotNull(call.argument<Int>("semester")),
                                requireNotNull(call.argument<String>("branch")),
                            ))
                        } catch (_: Exception) {
                            result.error("semester", "Could not configure semester alerts.", null)
                        }
                    }
                    if (enabled) withNotificationPermission(complete) else complete(true)
                }
                "cancel" -> {
                    CircularAlarms.cancel(this, call.arguments as String)
                    result.success(null)
                }
                "schedule" -> {
                    val complete: (Boolean) -> Unit = { allowed ->
                        try {
                            result.success(allowed && CircularAlarms.schedule(
                                this,
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<String>("title")),
                                requireNotNull(call.argument<Number>("deadline")).toLong(),
                                requireNotNull(call.argument<Number>("at")).toLong(),
                            ))
                        } catch (_: Exception) {
                            result.error("reminder", "Could not schedule the reminder.", null)
                        }
                    }
                    withNotificationPermission(complete)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.campusdesk/documents")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pages", "render" -> pdfWorker.execute {
                        try {
                            val file = checkedFile(requireNotNull(call.argument<String>("path")))
                            val output = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                                PdfRenderer(fd).use { renderer ->
                                    if (call.method == "pages") renderer.pageCount
                                    else render(renderer, requireNotNull(call.argument<Int>("page")))
                                }
                            }
                            runOnUiThread { result.success(output) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("pdf", "Could not read the PDF.", null) }
                        }
                    }
                    "share" -> {
                        try {
                            share(call)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("share", "Could not share the item.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CircularAlarms.permissionRequest) {
            val complete = permissionResult
            permissionResult = null
            complete?.invoke(!CircularAlarms.permissionNeeded(this))
        }
    }

    private fun checkedFile(path: String): File {
        val directory = File(filesDir, "circulars").canonicalFile
        val file = File(path).canonicalFile
        require(file.parentFile == directory && file.extension == "pdf")
        return file
    }

    private fun render(renderer: PdfRenderer, index: Int): ByteArray {
        renderer.openPage(index).use { page ->
            val scale = min(1440.0 / page.width, 1800.0 / page.height)
            val bitmap = Bitmap.createBitmap(
                (page.width * scale).roundToInt().coerceAtLeast(1),
                (page.height * scale).roundToInt().coerceAtLeast(1),
                Bitmap.Config.ARGB_8888,
            )
            try {
                bitmap.eraseColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                return ByteArrayOutputStream().use { bytes ->
                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)
                    bytes.toByteArray()
                }
            } finally {
                bitmap.recycle()
            }
        }
    }

    private fun share(call: MethodCall) {
        val path = call.argument<String>("path")
        val title = call.argument<String>("title") ?: "AKTU circular"
        val send = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_SUBJECT, title)
        val url = call.argument<String>("url")
        if (path != null) {
            val file = checkedFile(path)
            val uri = FileProvider.getUriForFile(this, "$packageName.documents", file)
            send.type = "application/pdf"
            send.putExtra(Intent.EXTRA_STREAM, uri)
            send.clipData = ClipData.newRawUri(title, uri)
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } else {
            send.type = "text/plain"
            send.putExtra(Intent.EXTRA_TEXT, requireNotNull(call.argument<String>("text") ?: url))
        }
        startActivity(Intent.createChooser(send, title))
    }

    override fun onDestroy() {
        permissionResult?.invoke(false)
        permissionResult = null
        reminderChannel?.setMethodCallHandler(null)
        pdfWorker.shutdown()
        super.onDestroy()
    }
}
