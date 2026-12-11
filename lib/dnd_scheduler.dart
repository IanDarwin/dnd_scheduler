import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'src/dnd_range.dart';

export 'src/dnd_range.dart';
export 'src/ics.dart' show IcsEvent, IcsParseResult, parseIcs;

/// How strict Do Not Disturb should be during a range (Android only).
enum DndMode {
  /// Only priority interruptions (as configured by the user) get through.
  priority(2),

  /// Silence everything.
  none(3),

  /// Only alarms get through.
  alarms(4);

  const DndMode(this.androidFilter);
  final int androidFilter;
}

/// What the plugin can actually do on this device.
enum DndCapability {
  /// Android: DND is switched on and off automatically.
  automatic,

  /// iOS: apps cannot change Focus/DND, so the plugin can only post a
  /// local notification at each start asking the user to turn it on.
  reminderOnly,
}

class DndScheduler {
  DndScheduler._();

  static const MethodChannel _channel = MethodChannel('dev.dndscheduler/methods');

  static DndCapability get capability =>
      Platform.isAndroid ? DndCapability.automatic : DndCapability.reminderOnly;

  /// Android: whether the user has granted "Do Not Disturb access".
  /// iOS: whether notification permission has been granted.
  static Future<bool> hasPermission() async =>
      await _channel.invokeMethod<bool>('hasPermission') ?? false;

  /// Android: opens the system "Do Not Disturb access" screen. The user must
  /// toggle your app on; there is no in-app dialog for this.
  /// iOS: shows the notification permission prompt.
  static Future<void> requestPermission() =>
      _channel.invokeMethod('requestPermission');

  /// Android 12+: whether exact alarms are allowed. If false, DND may switch
  /// on/off several minutes late. Always true on iOS and Android < 12.
  static Future<bool> canScheduleExactAlarms() async =>
      await _channel.invokeMethod<bool>('canScheduleExactAlarms') ?? true;

  /// Android 12+: opens the system screen to allow exact alarms.
  static Future<void> requestExactAlarmPermission() =>
      _channel.invokeMethod('requestExactAlarmPermission');

  /// Replaces any existing schedule with [ranges]. Overlapping or touching
  /// ranges are merged; ranges already in the past are dropped. A range
  /// that has already started turns DND on immediately.
  ///
  /// The schedule survives app restarts, device reboots, and time/time-zone
  /// changes. Returns the normalized ranges that were actually scheduled.
  static Future<List<DndRange>> schedule(
    List<DndRange> ranges, {
    DndMode mode = DndMode.priority,
    String reminderTitle = 'Turn on Do Not Disturb',
    String reminderBody = 'A scheduled quiet period is starting now.',
  }) async {
    final normalized = normalizeRanges(ranges);
    await _channel.invokeMethod('schedule', {
      'ranges': normalized.map((r) => r.toMap()).toList(),
      'filter': mode.androidFilter,
      'reminderTitle': reminderTitle,
      'reminderBody': reminderBody,
    });
    return normalized;
  }

  /// Adds [ranges] to the current schedule rather than replacing it.
  static Future<List<DndRange>> add(
    List<DndRange> ranges, {
    DndMode mode = DndMode.priority,
  }) async =>
      schedule([...await scheduled(), ...ranges], mode: mode);

  /// The ranges currently scheduled (past ranges are pruned automatically).
  static Future<List<DndRange>> scheduled() async {
    final raw = await _channel.invokeListMethod<Map>('getScheduled') ?? [];
    return raw.map(DndRange.fromMap).toList();
  }

  // ---- Receiving .ics files shared or opened from other apps ---------------

  static final StreamController<String> _incoming =
      StreamController<String>.broadcast();
  static bool _handlerInstalled = false;

  static void _installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'incomingChanged') {
        final text = await takeIncomingCalendar();
        if (text != null) _incoming.add(text);
      }
    });
  }

  /// Text of calendar (.ics) files that the user shares to, or opens with,
  /// your app while it is running. Feed each string to [parseIcs].
  ///
  /// Android: the plugin registers itself for "Share" and "Open with" of
  /// calendar files; no manifest changes are needed.
  /// iOS: the plugin receives files opened via "Open in" / "Copy to" (the app's
  /// Info.plist must declare the calendar document type; see the README).
  static Stream<String> get incomingCalendars {
    _installHandler();
    return _incoming.stream;
  }

  /// The calendar file that launched the app (or arrived while no one was
  /// listening), or null. Returns each file once. Call this at startup.
  static Future<String?> takeIncomingCalendar() {
    _installHandler();
    return _channel.invokeMethod<String>('takeIncomingCalendar');
  }

  /// Cancels every scheduled range. If DND is currently on because of this
  /// plugin, it is turned back off (restoring the user's previous setting).
  static Future<void> cancelAll() => _channel.invokeMethod('cancelAll');
}
