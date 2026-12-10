import 'package:dnd_scheduler/dnd_scheduler.dart';
import 'package:flutter/material.dart';

void main() => runApp(const MaterialApp(
      title: 'MeetingSilence',
      home: DemoPage(),
    ));

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});
  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> with WidgetsBindingObserver {
  String _status = '…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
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
