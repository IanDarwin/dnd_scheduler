import 'package:dnd_scheduler/src/dnd_range.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2028, 1, 1);

  test('parses compact ISO times without colons', () {
    final r = DndRange.parse('2028-05-12T0900', '2028-05-12T1200');
    expect(r.start, DateTime(2028, 5, 12, 9));
    expect(r.end, DateTime(2028, 5, 12, 12));
  });

  test('constructor saves in correct locations', () {
  	final start = DateTime(2028, 5, 12, 9, 15);
	final end = DateTime(2028, 5, 12, 16, 00);
	final r = DndRange(start, end);
	expect(r.start, start);
	expect(r.end, end);
  });

  test('rejects end before start', () {
    expect(() => DndRange.parse('2028-05-12T1200', '2028-05-12T0900'),
        throwsArgumentError);
  });

  test('keeps separate ranges separate and sorted', () {
    final out = normalizeRanges([
      DndRange.parse('2028-05-12T1300', '2028-05-12T1630'),
      DndRange.parse('2028-05-12T0900', '2028-05-12T1200'),
    ], now: now);
    expect(out, [
      DndRange.parse('2028-05-12T0900', '2028-05-12T1200'),
      DndRange.parse('2028-05-12T1300', '2028-05-12T1630'),
    ]);
  });

  test('merges overlapping, touching and nested ranges', () {
    final out = normalizeRanges([
      DndRange.parse('2028-05-12T0900', '2028-05-12T1100'),
      DndRange.parse('2028-05-12T1030', '2028-05-12T1200'), // overlaps
      DndRange.parse('2028-05-12T1200', '2028-05-12T1300'), // touches
      DndRange.parse('2028-05-12T0930', '2028-05-12T0945'), // nested
    ], now: now);
    expect(out, [DndRange.parse('2028-05-12T0900', '2028-05-12T1300')]);
  });

  test('drops ranges that have already ended', () {
    final out = normalizeRanges([
      DndRange.parse('2026-05-12T0900', '2026-05-12T1200'),
      DndRange.parse('2028-05-12T0900', '2028-05-12T1200'),
    ], now: now);
    expect(out, [DndRange.parse('2028-05-12T0900', '2028-05-12T1200')]);
  });
}
