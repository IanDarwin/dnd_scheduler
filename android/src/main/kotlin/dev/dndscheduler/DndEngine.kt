package dev.dndscheduler

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * All scheduling logic lives here so the plugin, alarm receiver and boot
 * receiver share one code path.
 *
 * Strategy: only ONE alarm is ever pending, for the next boundary (the next
 * start, or the end of the range we're in). When it fires, [sync] works out
 * what state DND should be in right now, applies it, and arms the next alarm.
 * This is self-correcting: a late alarm, a reboot, or a clock change all
 * converge on the right state the next time [sync] runs.
 */
object DndEngine {
    private const val TAG = "DndScheduler"
    private const val PREFS = "dev.dndscheduler.prefs"
    private const val KEY_RANGES = "ranges"            // JSON [[startMs,endMs],...]
    private const val KEY_FILTER = "filter"            // filter to apply in a range
    private const val KEY_ACTIVE = "active"            // true if WE turned DND on
    private const val KEY_PREV_FILTER = "prevFilter"   // user's filter before we did
    private const val REQUEST_CODE = 0xD0D

    data class Range(val start: Long, val end: Long)

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun nm(ctx: Context) = ctx.getSystemService(NotificationManager::class.java)
    private fun am(ctx: Context) = ctx.getSystemService(AlarmManager::class.java)

    // ---- persistence --------------------------------------------------------

    fun loadRanges(ctx: Context): List<Range> {
        val raw = prefs(ctx).getString(KEY_RANGES, null) ?: return emptyList()
        val arr = JSONArray(raw)
        return (0 until arr.length()).map {
            val pair = arr.getJSONArray(it)
            Range(pair.getLong(0), pair.getLong(1))
        }
    }

    private fun saveRanges(ctx: Context, ranges: List<Range>) {
        val arr = JSONArray()
        ranges.forEach { arr.put(JSONArray().put(it.start).put(it.end)) }
        prefs(ctx).edit().putString(KEY_RANGES, arr.toString()).apply()
    }

    /** Replaces the schedule. Ranges arrive already sorted and merged from Dart. */
    fun setSchedule(ctx: Context, ranges: List<Range>, filter: Int) {
        prefs(ctx).edit().putInt(KEY_FILTER, filter).apply()
        saveRanges(ctx, ranges)
        sync(ctx)
    }

    fun cancelAll(ctx: Context) {
        saveRanges(ctx, emptyList())
        sync(ctx) // turns DND off if we had it on, and cancels the alarm
    }

    // ---- permissions --------------------------------------------------------

    fun hasPolicyAccess(ctx: Context) = nm(ctx).isNotificationPolicyAccessGranted

    fun canScheduleExact(ctx: Context) =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || am(ctx).canScheduleExactAlarms()

    // ---- core ---------------------------------------------------------------

    @Synchronized
    fun sync(ctx: Context) {
        val now = System.currentTimeMillis()
        val ranges = loadRanges(ctx).filter { it.end > now }
        saveRanges(ctx, ranges) // prune past ranges

        val current = ranges.firstOrNull { now >= it.start && now < it.end }
        if (current != null) turnOn(ctx) else turnOff(ctx)

        val nextBoundary = current?.end ?: ranges.firstOrNull { it.start > now }?.start
        if (nextBoundary != null) armAlarm(ctx, nextBoundary) else cancelAlarm(ctx)
    }

    private fun turnOn(ctx: Context) {
        val p = prefs(ctx)
        if (!hasPolicyAccess(ctx)) {
            Log.w(TAG, "DND access not granted; cannot turn on Do Not Disturb.")
            return
        }
        val filter = p.getInt(KEY_FILTER, NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        if (!p.getBoolean(KEY_ACTIVE, false)) {
            p.edit()
                .putInt(KEY_PREV_FILTER, nm(ctx).currentInterruptionFilter)
                .putBoolean(KEY_ACTIVE, true)
                .apply()
        }
        nm(ctx).setInterruptionFilter(filter)
    }

    private fun turnOff(ctx: Context) {
        val p = prefs(ctx)
        if (!p.getBoolean(KEY_ACTIVE, false)) return // we never turned it on
        p.edit().putBoolean(KEY_ACTIVE, false).apply()
        if (!hasPolicyAccess(ctx)) return

        val ourFilter = p.getInt(KEY_FILTER, NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        // Only restore if the user hasn't changed DND themselves mid-range.
        if (nm(ctx).currentInterruptionFilter == ourFilter) {
            val prev = p.getInt(KEY_PREV_FILTER, NotificationManager.INTERRUPTION_FILTER_ALL)
            val restore = if (prev == NotificationManager.INTERRUPTION_FILTER_UNKNOWN)
                NotificationManager.INTERRUPTION_FILTER_ALL else prev
            nm(ctx).setInterruptionFilter(restore)
        }
    }

    // ---- alarms -------------------------------------------------------------

    private fun alarmIntent(ctx: Context): PendingIntent {
        val intent = Intent(ctx, DndAlarmReceiver::class.java)
        return PendingIntent.getBroadcast(
            ctx, REQUEST_CODE, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun armAlarm(ctx: Context, atMs: Long) {
        val pi = alarmIntent(ctx)
        val alarms = am(ctx)
        if (canScheduleExact(ctx)) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
        } else {
            // Without exact-alarm permission (Android 12+), this may fire late.
            Log.w(TAG, "Exact alarms not permitted; DND timing may be delayed.")
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pi)
        }
    }

    private fun cancelAlarm(ctx: Context) = am(ctx).cancel(alarmIntent(ctx))
}
