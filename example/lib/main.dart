import 'dart:async';

import 'package:dnd_scheduler/dnd_scheduler.dart';
import 'package:flutter/material.dart';

import 'import_page.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

void main() => runApp(MaterialApp(
      title: 'MeetingSilence',
      navigatorKey: _navigatorKey,
      home: const DemoPage(),
    ));

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});
  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> with WidgetsBindingObserver {
  String _status = '…';
  StreamSubscription<String>? _incoming;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();

    // A calendar file shared/opened while the app is running...
    _incoming = DndScheduler.incomingCalendars.listen(_onCalendarText);
    // ...or the one that launched the app.
    DndScheduler.takeIncomingCalendar().then((text) {
      if (text != null) _onCalendarText(text);
    });
  }

  @override
  void dispose() {
    _incoming?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _onCalendarText(String text) async {
    final nav = _navigatorKey.currentState;
    if (nav == null) return;
    final result = parseIcs(text);
    final count = await nav.push<int>(
        MaterialPageRoute(builder: (_) => ImportPage(result: result)));
    if (count != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Quiet time set for $count '
              '${count == 1 ? 'meeting' : 'meetings'}.')));
    }
    _refresh();
  }

  /// A built-in invite (relative to now) so the import screen can be tried
  /// without sharing a real file.
  void _importSample() {
    String f(DateTime d) =>
        '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}'
        'T${d.hour.toString().padLeft(2, '0')}${d.minute.toString().padLeft(2, '0')}00';
    final t = DateTime.now().add(const Duration(days: 1));
    DateTime at(int h, int m) => DateTime(t.year, t.month, t.day, h, m);
    _onCalendarText([
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'BEGIN:VEVENT',
      'UID:sample-1',
      'SUMMARY:Design review',
      'DTSTART:${f(at(10, 0))}',
      'DTEND:${f(at(11, 0))}',
      'END:VEVENT',
      'BEGIN:VEVENT',
      'UID:sample-2',
      'SUMMARY:Standup (Mon/Wed/Fri)',
      'DTSTART:${f(at(9, 30))}',
      'DTEND:${f(at(9, 45))}',
      'RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=6',
      'END:VEVENT',
      'BEGIN:VEVENT',
      'UID:sample-3',
      'SUMMARY:Company holiday (all-day, skipped)',
      'DTSTART;VALUE=DATE:${f(t).substring(0, 8)}',
      'END:VEVENT',
      'END:VCALENDAR',
    ].join('\r\n'));
  }

  // Re-check permissions when the user comes back from Settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final perm = await DndScheduler.hasPermission();
    final exact = await DndScheduler.canScheduleExactAlarms();
    final ranges = await DndScheduler.scheduled();
    setState(() => _status = 'Mode: ${DndScheduler.capability.name}\n'
        'Permission: $perm   Exact alarms: $exact\n\n'
        '${ranges.isEmpty ? 'Nothing scheduled' : ranges.join('\n')}');
  }

  Future<void> _scheduleExample() async {
    await DndScheduler.schedule([
      DndRange.parse('2028-05-12T0900', '2028-05-12T1200'),
      DndRange.parse('2028-05-12T1300', '2028-05-12T1630'),
    ]);
    _refresh();
  }

  Future<void> _scheduleTest() async {
    // Starts in 1 minute, lasts 2 minutes: handy for checking it works.
    final start = DateTime.now().add(const Duration(minutes: 1));
    await DndScheduler.schedule(
        [DndRange(start, start.add(const Duration(minutes: 2)))]);
    _refresh();
  }

  /// Shows a date picker then a time picker; null if the user cancels either.
  Future<DateTime?> _pickDateTime({
    required String label,
    required DateTime initial,
    required DateTime earliest,
  }) async {
    final date = await showDatePicker(
      context: context,
      helpText: '$label: date',
      initialDate: initial,
      firstDate: DateTime(earliest.year, earliest.month, earliest.day),
      lastDate: DateTime(earliest.year + 5),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      helpText: '$label: time',
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  /// Asks for a start, then an end that defaults to start + 1 hour,
  /// and adds the result to the schedule.
  Future<void> _setQuietTime() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await DndScheduler.hasPermission()) {
      await DndScheduler.requestPermission();
      messenger.showSnackBar(const SnackBar(
          content: Text('Grant permission, come back, and tap again.')));
      return;
    }
    if (!mounted) return;

    final now = DateTime.now();
    // Default start: the top of the next hour.
    final defaultStart = DateTime(now.year, now.month, now.day, now.hour + 1);
    final start = await _pickDateTime(
        label: 'Quiet time starts', initial: defaultStart, earliest: now);
    if (start == null || !mounted) return;

    final end = await _pickDateTime(
        label: 'Quiet time ends',
        initial: start.add(const Duration(hours: 1)),
        earliest: start);
    if (end == null) return;

    if (!end.isAfter(start)) {
      messenger.showSnackBar(
          const SnackBar(content: Text('The end must be after the start.')));
      return;
    }
    await DndScheduler.add([DndRange(start, end)]);
    _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('MeetingSilence')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(_status),
          const SizedBox(height: 16),
          FilledButton.icon(
              onPressed: _setQuietTime,
              icon: const Icon(Icons.notifications_off),
              label: const Text('Set a Quiet Time')),
          OutlinedButton(
              onPressed: _importSample,
              child: const Text('Try a sample calendar invite')),
          OutlinedButton(
              onPressed: DndScheduler.requestPermission,
              child: const Text('Grant permission')),
          OutlinedButton(
              onPressed: DndScheduler.requestExactAlarmPermission,
              child: const Text('Grant exact alarms (Android 12+)')),
          OutlinedButton(
              onPressed: _scheduleExample,
              child: const Text('Schedule example ranges (May 2028)')),
          OutlinedButton(
              onPressed: _scheduleTest,
              child: const Text('Test: DND in 1 min for 2 min')),
          OutlinedButton(
              onPressed: () async {
                await DndScheduler.cancelAll();
                _refresh();
              },
              child: const Text('Cancel all')),
        ]),
      );
}
