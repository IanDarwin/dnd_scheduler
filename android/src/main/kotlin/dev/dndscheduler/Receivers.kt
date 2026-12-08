package dev.dndscheduler

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Fires at each range boundary. */
class DndAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        DndEngine.sync(context.applicationContext)
    }
}

/**
 * Alarms are wiped on reboot and may need re-arming after clock, time-zone,
 * app-update or exact-alarm-permission changes. All of these just re-sync.
 */
class DndRescheduleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        DndEngine.sync(context.applicationContext)
    }
}
