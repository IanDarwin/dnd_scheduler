import 'package:dnd_scheduler/src/ics.dart';
import 'package:flutter_test/flutter_test.dart';

String cal(String events) =>
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//test//EN\r\n$events'
    'END:VCALENDAR\r\n';

String ev(List<String> lines) => 'BEGIN:VEVENT\r\n${lines.join('\r\n')}\r\nEND:VEVENT\r\n';

/// Instants are compared as UTC so the tests pass in any device time zone.
List<String> starts(IcsParseResult r) =>
    r.events.map((e) => e.start.toUtc().toIso8601String()).toList();

void main() {
  final from = DateTime.utc(2027, 1, 1);
  final until = DateTime.utc(2027, 12, 31);

  IcsParseResult parse(String text, {bool allDay = false, bool free = false}) =>
      parseIcs(text,
          from: from,
          recurrenceUntil: until,
          includeAllDay: allDay,
          includeFree: free);

  test('UTC event', () {
    final r = parse(cal(ev([
      'UID:a',
      'SUMMARY:Standup',
      'DTSTART:20270512T130000Z',
      'DTEND:20270512T140000Z',
    ])));
    expect(r.events, hasLength(1));
    expect(r.events.single.summary, 'Standup');
    expect(starts(r), ['2027-05-12T13:00:00.000Z']);
    expect(r.events.single.end.toUtc().toIso8601String(),
        '2027-05-12T14:00:00.000Z');
  });

  test('TZID event is converted using that zone (EDT = UTC-4)', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART;TZID=America/New_York:20270512T090000',
      'DTEND;TZID=America/New_York:20270512T100000',
    ])));
    expect(starts(r), ['2027-05-12T13:00:00.000Z']);
  });

  test('floating time is device-local', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART:20270512T090000',
      'DTEND:20270512T100000',
    ])));
    expect(r.events.single.start, DateTime(2027, 5, 12, 9));
  });

  test('Windows zone names are understood', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART;TZID=Central Standard Time:20270512T100000',
      'DTEND;TZID=Central Standard Time:20270512T110000',
    ])));
    expect(starts(r), ['2027-05-12T15:00:00.000Z']);
    expect(r.warnings, isEmpty);
  });

  test('unknown zone falls back to device time and warns', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART;TZID=Mars/Olympus:20270512T090000',
      'DTEND;TZID=Mars/Olympus:20270512T100000',
    ])));
    expect(r.events.single.start, DateTime(2027, 5, 12, 9));
    expect(r.events.single.zoneApproximate, isTrue);
    expect(r.warnings, isNotEmpty);
  });

  test('DURATION instead of DTEND', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART:20270512T130000Z',
      'DURATION:PT1H30M',
    ])));
    expect(r.events.single.end.toUtc().toIso8601String(),
        '2027-05-12T14:30:00.000Z');
  });

  test('folded lines and escaped text', () {
    final r = parse(cal('BEGIN:VEVENT\r\nUID:a\r\n'
        'SUMMARY:Budget\\, Q3 \r\n review\r\n'
        'DTSTART:20270512T130000Z\r\nDTEND:20270512T140000Z\r\n'
        'END:VEVENT\r\n'));
    expect(r.events.single.summary, 'Budget, Q3 review');
  });

  test('alarms inside an event do not leak properties', () {
    final r = parse(cal('BEGIN:VEVENT\r\nUID:a\r\n'
        'DTSTART:20270512T130000Z\r\nDTEND:20270512T140000Z\r\n'
        'BEGIN:VALARM\r\nTRIGGER:-PT15M\r\nDTSTART:20300101T000000Z\r\nEND:VALARM\r\n'
        'END:VEVENT\r\n'));
    expect(starts(r), ['2027-05-12T13:00:00.000Z']);
  });

  test('all-day, cancelled and free events are skipped by default', () {
    final text = cal([
      ev(['UID:1', 'DTSTART;VALUE=DATE:20270512', 'DTEND;VALUE=DATE:20270513']),
      ev([
        'UID:2',
        'STATUS:CANCELLED',
        'DTSTART:20270512T130000Z',
        'DTEND:20270512T140000Z'
      ]),
      ev([
        'UID:3',
        'TRANSP:TRANSPARENT',
        'DTSTART:20270512T150000Z',
        'DTEND:20270512T160000Z'
      ]),
    ].join());
    expect(parse(text).events, isEmpty);
    expect(parse(text, allDay: true).events.map((e) => e.uid), ['1']);
    expect(parse(text, free: true).events.map((e) => e.uid), ['3']);
  });

  test('events already over are dropped; later ones sorted', () {
    final r = parse(cal([
      ev(['UID:b', 'DTSTART:20270601T130000Z', 'DTEND:20270601T140000Z']),
      ev(['UID:old', 'DTSTART:20260601T130000Z', 'DTEND:20260601T140000Z']),
      ev(['UID:a', 'DTSTART:20270501T130000Z', 'DTEND:20270501T140000Z']),
    ].join()));
    expect(r.events.map((e) => e.uid), ['a', 'b']);
  });

  test('weekly BYDAY with COUNT', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART;TZID=America/New_York:20270510T090000', // a Monday
      'DTEND;TZID=America/New_York:20270510T100000',
      'RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=4',
    ])));
    expect(starts(r), [
      '2027-05-10T13:00:00.000Z',
      '2027-05-12T13:00:00.000Z',
      '2027-05-17T13:00:00.000Z',
      '2027-05-19T13:00:00.000Z',
    ]);
    expect(r.events.every((e) => e.recurring), isTrue);
  });

  test('a weekly 9am meeting stays at 9am local across the DST change', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART;TZID=America/New_York:20270301T090000',
      'DTEND;TZID=America/New_York:20270301T100000',
      'RRULE:FREQ=WEEKLY;COUNT=3',
    ])));
    expect(starts(r), [
      '2027-03-01T14:00:00.000Z', // EST
      '2027-03-08T14:00:00.000Z', // EST
      '2027-03-15T13:00:00.000Z', // EDT: clocks changed on 14 March
    ]);
    // Every occurrence keeps its 1 hour length.
    expect(r.events.every((e) => e.end.difference(e.start).inMinutes == 60),
        isTrue);
  });

  test('UNTIL ends the series', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART:20270510T130000Z',
      'DTEND:20270510T140000Z',
      'RRULE:FREQ=DAILY;UNTIL=20270512T235959Z',
    ])));
    expect(starts(r), [
      '2027-05-10T13:00:00.000Z',
      '2027-05-11T13:00:00.000Z',
      '2027-05-12T13:00:00.000Z',
    ]);
  });

  test('recurrence is cut off at recurrenceUntil', () {
    final r = parseIcs(
      cal(ev([
        'UID:a',
        'DTSTART:20270510T130000Z',
        'DTEND:20270510T140000Z',
        'RRULE:FREQ=DAILY',
      ])),
      from: from,
      recurrenceUntil: DateTime.utc(2027, 5, 12, 23),
    );
    expect(r.events, hasLength(3));
  });

  test('a long-running series starts from today, not from its first date', () {
    final r = parseIcs(
      cal(ev([
        'UID:a',
        'DTSTART:20200101T130000Z',
        'DTEND:20200101T140000Z',
        'RRULE:FREQ=DAILY',
      ])),
      from: DateTime.utc(2027, 5, 10),
      recurrenceUntil: DateTime.utc(2027, 5, 12, 23),
    );
    expect(starts(r), [
      '2027-05-10T13:00:00.000Z',
      '2027-05-11T13:00:00.000Z',
      '2027-05-12T13:00:00.000Z',
    ]);
  });

  test('EXDATE removes one occurrence', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART;TZID=America/New_York:20270510T090000',
      'DTEND;TZID=America/New_York:20270510T100000',
      'RRULE:FREQ=DAILY;COUNT=3',
      'EXDATE;TZID=America/New_York:20270511T090000',
    ])));
    expect(starts(r), [
      '2027-05-10T13:00:00.000Z',
      '2027-05-12T13:00:00.000Z',
    ]);
  });

  test('RECURRENCE-ID override moves one occurrence', () {
    final r = parse(cal([
      ev([
        'UID:a',
        'DTSTART:20270510T130000Z',
        'DTEND:20270510T140000Z',
        'RRULE:FREQ=DAILY;COUNT=3',
      ]),
      ev([
        'UID:a',
        'RECURRENCE-ID:20270511T130000Z',
        'DTSTART:20270511T180000Z',
        'DTEND:20270511T190000Z',
      ]),
    ].join()));
    expect(starts(r), [
      '2027-05-10T13:00:00.000Z',
      '2027-05-11T18:00:00.000Z',
      '2027-05-12T13:00:00.000Z',
    ]);
  });

  test('a cancelled override removes just that occurrence', () {
    final r = parse(cal([
      ev([
        'UID:a',
        'DTSTART:20270510T130000Z',
        'DTEND:20270510T140000Z',
        'RRULE:FREQ=DAILY;COUNT=3',
      ]),
      ev([
        'UID:a',
        'STATUS:CANCELLED',
        'RECURRENCE-ID:20270511T130000Z',
        'DTSTART:20270511T130000Z',
        'DTEND:20270511T140000Z',
      ]),
    ].join()));
    expect(starts(r), [
      '2027-05-10T13:00:00.000Z',
      '2027-05-12T13:00:00.000Z',
    ]);
  });

  test('monthly on the 2nd Tuesday', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART;TZID=America/New_York:20270511T140000', // 2nd Tue of May
      'DTEND;TZID=America/New_York:20270511T150000',
      'RRULE:FREQ=MONTHLY;BYDAY=2TU;COUNT=3',
    ])));
    expect(starts(r), [
      '2027-05-11T18:00:00.000Z',
      '2027-06-08T18:00:00.000Z',
      '2027-07-13T18:00:00.000Z',
    ]);
  });

  test('monthly on the last Friday', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART:20270528T130000Z',
      'DTEND:20270528T140000Z',
      'RRULE:FREQ=MONTHLY;BYDAY=-1FR;COUNT=2',
    ])));
    expect(starts(r), [
      '2027-05-28T13:00:00.000Z',
      '2027-06-25T13:00:00.000Z',
    ]);
  });

  test('every other week', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART:20270510T130000Z',
      'DTEND:20270510T140000Z',
      'RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=3',
    ])));
    expect(starts(r), [
      '2027-05-10T13:00:00.000Z',
      '2027-05-24T13:00:00.000Z',
      '2027-06-07T13:00:00.000Z',
    ]);
  });

  test('unsupported frequency imports the first occurrence and warns', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART:20270510T130000Z',
      'DTEND:20270510T140000Z',
      'RRULE:FREQ=HOURLY;COUNT=5',
    ])));
    expect(r.events, hasLength(1));
    expect(r.warnings, isNotEmpty);
  });

  test('garbage input yields nothing and does not throw', () {
    expect(parse('not a calendar').events, isEmpty);
    expect(parse('').events, isEmpty);
  });

  test('toRange pads the meeting', () {
    final r = parse(cal(ev([
      'UID:a',
      'DTSTART:20270512T130000Z',
      'DTEND:20270512T140000Z',
    ])));
    final range = r.events.single
        .toRange(before: const Duration(minutes: 5), after: const Duration(minutes: 2));
    expect(range.start.toUtc().toIso8601String(), '2027-05-12T12:55:00.000Z');
    expect(range.end.toUtc().toIso8601String(), '2027-05-12T14:02:00.000Z');
  });
}
