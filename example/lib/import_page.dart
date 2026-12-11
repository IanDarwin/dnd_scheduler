import 'package:dnd_scheduler/dnd_scheduler.dart';
import 'package:flutter/material.dart';

/// Lets the user pick which meetings from a calendar file to silence.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.result});
  final IcsParseResult result;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  late final Set<int> _selected = {
    for (var i = 0; i < widget.result.events.length; i++) i,
  };
  int _minutesBefore = 0;
  bool _busy = false;

  String _when(BuildContext context, IcsEvent e) {
    final l = MaterialLocalizations.of(context);
    String t(DateTime d) => l.formatTimeOfDay(TimeOfDay.fromDateTime(d));
    final sameDay = e.start.year == e.end.year &&
        e.start.month == e.end.month &&
        e.start.day == e.end.day;
    return sameDay
        ? '${l.formatMediumDate(e.start)}, ${t(e.start)} – ${t(e.end)}'
        : '${l.formatMediumDate(e.start)} ${t(e.start)} – '
            '${l.formatMediumDate(e.end)} ${t(e.end)}';
  }

  Future<void> _silence() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (!await DndScheduler.hasPermission()) {
      await DndScheduler.requestPermission();
      messenger.showSnackBar(const SnackBar(
          content: Text('Grant permission, come back, and tap again.')));
      return;
    }
    setState(() => _busy = true);
    final events = widget.result.events;
    final ranges = [
      for (final i in _selected.toList()..sort())
        events[i].toRange(before: Duration(minutes: _minutesBefore)),
    ];
    await DndScheduler.add(ranges);
    navigator.pop(ranges.length);
  }

  @override
  Widget build(BuildContext context) {
    final events = widget.result.events;
    return Scaffold(
      appBar: AppBar(title: const Text('Import meetings')),
      body: events.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No upcoming timed meetings found in that file.'
                  '${widget.result.warnings.isEmpty ? '' : '\n\n${widget.result.warnings.join('\n')}'}',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                if (widget.result.warnings.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.all(12),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(widget.result.warnings.join('\n')),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    const Expanded(child: Text('Start quiet time early by')),
                    DropdownButton<int>(
                      value: _minutesBefore,
                      items: const [0, 1, 2, 5, 10]
                          .map((m) => DropdownMenuItem(
                              value: m, child: Text(m == 0 ? 'no' : '$m min')))
                          .toList(),
                      onChanged: (v) => setState(() => _minutesBefore = v ?? 0),
                    ),
                  ]),
                ),
                for (var i = 0; i < events.length; i++)
                  CheckboxListTile(
                    value: _selected.contains(i),
                    onChanged: (v) => setState(
                        () => v == true ? _selected.add(i) : _selected.remove(i)),
                    title: Text(events[i].summary),
                    subtitle: Text([
                      _when(context, events[i]),
                      if (events[i].recurring) 'repeats',
                      if (events[i].zoneApproximate) 'unknown time zone, used this device\'s',
                    ].join(' · ')),
                  ),
              ],
            ),
      floatingActionButton: events.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _selected.isEmpty || _busy ? null : _silence,
              icon: const Icon(Icons.notifications_off),
              label: Text('Silence ${_selected.length} '
                  '${_selected.length == 1 ? 'meeting' : 'meetings'}'),
            ),
    );
  }
}
