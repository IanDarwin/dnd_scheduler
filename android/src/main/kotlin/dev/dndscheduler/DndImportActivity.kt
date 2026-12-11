package dev.dndscheduler

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.widget.Toast
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Invisible entry point for calendar files that the user shares ("Share" ->
 * this app) or opens ("Open with" -> this app).
 *
 * It must read the file right here: the sending app only grants read access
 * to the activity that received the intent. The text is copied into the cache
 * dir and the host app's main activity is brought forward with the path, so
 * the plugin there can hand the text to Dart.
 */
class DndImportActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            handle(intent)
        } catch (e: Exception) {
            Log.w(TAG, "Could not import calendar", e)
            toast("Could not read that calendar file.")
        } finally {
            finish()
        }
    }

    private fun handle(i: Intent?) {
        if (i == null) return
        val text: String? = when (i.action) {
            Intent.ACTION_SEND -> streamUri(i)?.let(::readUri) ?: i.getStringExtra(Intent.EXTRA_TEXT)
            Intent.ACTION_VIEW -> i.data?.let(::readUri)
            else -> null
        }
        if (text == null || !text.contains("BEGIN:VCALENDAR", ignoreCase = true)) {
            toast("That doesn't look like a calendar file.")
            return
        }

        val file = File(cacheDir, "incoming-calendar.ics")
        file.writeText(text, Charsets.UTF_8)

        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return
        // An explicit component with our own action (not the MAIN/LAUNCHER intent)
        // so a running app receives onNewIntent instead of just being resumed.
        val target = Intent(ACTION_IMPORT)
            .setComponent(launch.component)
            .putExtra(EXTRA_PATH, file.absolutePath)
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
        startActivity(target)
    }

    private fun streamUri(i: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        }

    /** Reads at most [MAX_BYTES]; returns null if the file is larger. */
    private fun readUri(uri: Uri): String? {
        contentResolver.openInputStream(uri)?.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(16 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                out.write(buf, 0, n)
                if (out.size() > MAX_BYTES) return null
            }
            return out.toString("UTF-8")
        }
        return null
    }

    private fun toast(msg: String) = Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()

    companion object {
        private const val TAG = "DndScheduler"
        private const val MAX_BYTES = 5 * 1024 * 1024
        const val ACTION_IMPORT = "dev.dndscheduler.action.IMPORT_CALENDAR"
        const val EXTRA_PATH = "dev.dndscheduler.extra.CALENDAR_PATH"
    }
}
