/// A single window during which Do Not Disturb should be on.
class DndRange {
  DndRange(this.start, this.end) {
    if (!end.isAfter(start)) {
      throw ArgumentError('DndRange end ($end) must be after start ($start).');
    }
  }

  /// Parses ISO-8601 strings. Colons in the time are optional, so both
  /// "2028-05-12T09:00" and "2028-05-12T0900" work. Strings without a
  /// zone offset are treated as device-local time.
  factory DndRange.parse(String start, String end) =>
      DndRange(DateTime.parse(start), DateTime.parse(end));

  final DateTime start;
  final DateTime end;

  int get startMs => start.millisecondsSinceEpoch;
  int get endMs => end.millisecondsSinceEpoch;

  Map<String, int> toMap() => {'start': startMs, 'end': endMs};

  static DndRange fromMap(Map<dynamic, dynamic> m) => DndRange(
        DateTime.fromMillisecondsSinceEpoch(m['start'] as int),
        DateTime.fromMillisecondsSinceEpoch(m['end'] as int),
      );

  @override
  bool operator ==(Object other) =>
      other is DndRange && other.startMs == startMs && other.endMs == endMs;

  @override
  int get hashCode => Object.hash(startMs, endMs);

  @override
  String toString() =>
      'DndRange(${start.toIso8601String()} → ${end.toIso8601String()})';
}

/// Sorts ranges, drops ones that have already ended, and merges any that
/// overlap or touch, so the native side never gets conflicting start/stop
/// alarms (e.g. range A ending in the middle of range B).
List<DndRange> normalizeRanges(Iterable<DndRange> ranges, {DateTime? now}) {
  final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final sorted = ranges.where((r) => r.endMs > nowMs).toList()
    ..sort((a, b) => a.startMs.compareTo(b.startMs));

  final merged = <DndRange>[];
  for (final r in sorted) {
    if (merged.isNotEmpty && r.startMs <= merged.last.endMs) {
      final last = merged.removeLast();
      merged.add(DndRange(
        last.start,
        r.endMs > last.endMs ? r.end : last.end,
      ));
    } else {
      merged.add(r);
    }
  }
  return merged;
}
