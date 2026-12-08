import 'package:dnd_scheduler/dnd_scheduler.dart';
import 'package:flutter/material.dart';

void main() => runApp(const MaterialApp(home: DemoPage()));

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

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('DND Scheduler')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(_status),
          const SizedBox(height: 16),
          FilledButton(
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
