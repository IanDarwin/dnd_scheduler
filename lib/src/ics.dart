import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'dnd_range.dart';

/// One occurrence of a meeting found in an iCalendar (.ics) file.
///
/// A recurring meeting produces one [IcsEvent] per occurrence.
class IcsEvent {
  const IcsEvent({
    required this.uid,
    required this.summary,
    required this.start,
    required this.end,
    this.allDay = false,
    this.recurring = false,
    this.zoneApproximate = false,
  });

  final String uid;
  final String summary;

  /// Absolute instants, expressed in device-local time.
  final DateTime start;
  final DateTime end;

  final bool allDay;

  /// True if this is one occurrence of a repeating series.
  final bool recurring;

  /// True if the file named a time zone we could not resolve, so the
  /// device's own zone was assumed. Worth showing a warning to the user.
  final bool zoneApproximate;

  /// The Do Not Disturb range for this meeting, optionally padded.
  DndRange toRange({
    Duration before = Duration.zero,
    Duration after = Duration.zero,
  }) =>
      DndRange(start.subtract(before), end.add(after));

  @override
  String toString() => 'IcsEvent($summary, $start → $end)';
}

class IcsParseResult {
  const IcsParseResult(this.events, this.warnings);

  /// Upcoming occurrences, sorted by start time.
  final List<IcsEvent> events;

  /// Human-readable notes about things that were skipped or approximated.
  final List<String> warnings;
}

/// Parses iCalendar text (RFC 5545) into upcoming meetings.
///
/// - [from]: occurrences that end before this are dropped (default: now).
/// - [recurrenceUntil]: how far ahead to expand repeating meetings
///   (default: 90 days after [from]). One-off events are never cut off.
/// - [includeAllDay]: all-day events (birthdays, holidays) are skipped
///   unless this is true.
/// - [includeFree]: events marked "free" (TRANSP:TRANSPARENT) are skipped
///   unless this is true.
///
/// Supported: UTC, floating and TZID times (IANA names, common Windows
/// names), DURATION, cancelled events, and recurrence via RRULE
/// (DAILY / WEEKLY+BYDAY / MONTHLY+BYMONTHDAY or ordinal BYDAY / YEARLY,
/// INTERVAL, COUNT, UNTIL), EXDATE and RECURRENCE-ID overrides.
/// Anything else is reported in [IcsParseResult.warnings].
IcsParseResult parseIcs(
  String text, {
  DateTime? from,
  DateTime? recurrenceUntil,
  bool includeAllDay = false,
  bool includeFree = false,
}) {
  final start = from ?? DateTime.now();
  return _IcsParser(
    fromMs: start.millisecondsSinceEpoch,
    untilMs: (recurrenceUntil ?? start.add(const Duration(days: 90)))
        .millisecondsSinceEpoch,
    includeAllDay: includeAllDay,
    includeFree: includeFree,
  ).run(text);
}

// ---------------------------------------------------------------------------
// Internals
// ---------------------------------------------------------------------------

class _Prop {
  _Prop(this.params, this.value);
  final Map<String, String> params;
  final String value;
}

class _Comp {
  final Map<String, List<_Prop>> props = {};
  void add(String name, _Prop p) => (props[name] ??= []).add(p);
  _Prop? first(String name) {
    final l = props[name];
    return (l == null || l.isEmpty) ? null : l.first;
  }

  List<_Prop> all(String name) => props[name] ?? const [];
}

class _Zone {
  const _Zone.floating({this.approximate = false})
      : utc = false,
        loc = null;
  const _Zone.utc()
      : utc = true,
        loc = null,
        approximate = false;
  const _Zone.named(this.loc)
      : utc = false,
        approximate = false;

  final bool utc;
  final tz.Location? loc;
  final bool approximate;
}

class _When {
  _When(this.naive, this.zone, this.dateOnly);

  /// Wall-clock fields, stored in a UTC DateTime purely so arithmetic never
  /// meets a DST gap. Not an instant: see [_IcsParser._instant].
  final DateTime naive;
  final _Zone zone;
  final bool dateOnly;
}

typedef _ByDay = ({int ord, int wd});

final _dtRe =
    RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$');
final _durRe = RegExp(
    r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$');
final _byDayRe = RegExp(r'^([+-]?\d+)?(MO|TU|WE|TH|FR|SA|SU)$');

const _weekdays = {'MO': 1, 'TU': 2, 'WE': 3, 'TH': 4, 'FR': 5, 'SA': 6, 'SU': 7};

/// Outlook / Exchange write Windows zone names instead of IANA ones.
const _windowsZones = {
  'UTC': 'UTC',
  'Eastern Standard Time': 'America/New_York',
  'Central Standard Time': 'America/Chicago',
  'Mountain Standard Time': 'America/Denver',
  'US Mountain Standard Time': 'America/Phoenix',
  'Pacific Standard Time': 'America/Los_Angeles',
  'Alaskan Standard Time': 'America/Anchorage',
  'Hawaiian Standard Time': 'Pacific/Honolulu',
  'Atlantic Standard Time': 'America/Halifax',
  'Newfoundland Standard Time': 'America/St_Johns',
  'Canada Central Standard Time': 'America/Regina',
  'Mexico Standard Time': 'America/Mexico_City',
  'E. South America Standard Time': 'America/Sao_Paulo',
  'Argentina Standard Time': 'America/Argentina/Buenos_Aires',
  'GMT Standard Time': 'Europe/London',
  'Greenwich Standard Time': 'Atlantic/Reykjavik',
  'W. Europe Standard Time': 'Europe/Berlin',
  'Central Europe Standard Time': 'Europe/Budapest',
  'Central European Standard Time': 'Europe/Warsaw',
  'Romance Standard Time': 'Europe/Paris',
  'E. Europe Standard Time': 'Europe/Chisinau',
  'FLE Standard Time': 'Europe/Kiev',
  'GTB Standard Time': 'Europe/Bucharest',
  'Russian Standard Time': 'Europe/Moscow',
  'Turkey Standard Time': 'Europe/Istanbul',
  'Israel Standard Time': 'Asia/Jerusalem',
  'Egypt Standard Time': 'Africa/Cairo',
  'South Africa Standard Time': 'Africa/Johannesburg',
  'Arab Standard Time': 'Asia/Riyadh',
  'Arabian Standard Time': 'Asia/Dubai',
  'India Standard Time': 'Asia/Kolkata',
  'China Standard Time': 'Asia/Shanghai',
  'Singapore Standard Time': 'Asia/Singapore',
  'Tokyo Standard Time': 'Asia/Tokyo',
  'Korea Standard Time': 'Asia/Seoul',
  'W. Australia Standard Time': 'Australia/Perth',
  'E. Australia Standard Time': 'Australia/Brisbane',
  'AUS Eastern Standard Time': 'Australia/Sydney',
  'New Zealand Standard Time': 'Pacific/Auckland',
};

bool _tzReady = false;
void _ensureTimeZones() {
  if (_tzReady) return;
  tzdata.initializeTimeZones();
  _tzReady = true;
}

class _IcsParser {
  _IcsParser({
    required this.fromMs,
    required this.untilMs,
    required this.includeAllDay,
    required this.includeFree,
  });

  final int fromMs;
  final int untilMs;
  final bool includeAllDay;
  final bool includeFree;

  final Set<String> _warnings = {};
  final Map<String, _Zone> _zones = {};

  IcsParseResult run(String text) {
    final comps = _readEvents(text);

    // Occurrences of a repeating series that were moved or cancelled
    // individually (RECURRENCE-ID). The generated occurrence is dropped;
    // a moved one is emitted below as its own event.
    final overridden = <String, Set<int>>{};
    for (final c in comps) {
      final rid = c.first('RECURRENCE-ID');
      final uid = c.first('UID')?.value;
      if (rid == null || uid == null) continue;
      final s = _when(c.first('DTSTART'), const _Zone.floating());
      final w = _whenFrom(rid.value, rid.params, s?.zone ?? const _Zone.floating());
      if (w != null) (overridden[uid] ??= {}).add(_instant(w.naive, w.zone));
    }

    final out = <IcsEvent>[];
    final seen = <String>{};

    for (final c in comps) {
      final uid = c.first('UID')?.value ?? '';
      final summary = _unescape(c.first('SUMMARY')?.value ?? '(no title)');
      if (c.first('STATUS')?.value.toUpperCase() == 'CANCELLED') continue;
      if (!includeFree &&
          c.first('TRANSP')?.value.toUpperCase() == 'TRANSPARENT') {
        continue;
      }

      final s = _when(c.first('DTSTART'), const _Zone.floating());
      if (s == null) {
        _warnings.add('Skipped "$summary": no usable start time.');
        continue;
      }
      if (s.dateOnly && !includeAllDay) continue;

      final startMs = _instant(s.naive, s.zone);
      final endMs = _endMs(c, s, startMs, summary);
      if (endMs == null || endMs <= startMs) {
        _warnings.add('Skipped "$summary": no usable end time or duration.');
        continue;
      }
      final durationMs = endMs - startMs;

      final rrule = c.first('RRULE');
      final isOverride = c.first('RECURRENCE-ID') != null;
      final recurring = rrule != null && !isOverride;

      List<int> starts;
      if (!recurring) {
        starts = [startMs];
      } else {
        final excluded = <int>{};
        for (final p in c.all('EXDATE')) {
          for (final v in p.value.split(',')) {
            final w = _whenFrom(v, p.params, s.zone);
            if (w != null) excluded.add(_instant(w.naive, w.zone));
          }
        }
        if (c.first('RDATE') != null) {
          _warnings.add('"$summary": RDATE extra dates are not supported.');
        }
        starts = _expand(
          rrule!.value,
          s,
          fromMs - durationMs,
          summary,
        ).where((ms) => !excluded.contains(ms)).toList();
      }

      final skip = overridden[uid] ?? const <int>{};
      for (final ms in starts) {
        if (recurring && skip.contains(ms)) continue;
        if (ms + durationMs <= fromMs) continue; // already over
        if (!seen.add('${uid.isEmpty ? summary : uid}|$ms')) continue; // duplicate in the feed
        out.add(IcsEvent(
          uid: uid,
          summary: summary,
          start: DateTime.fromMillisecondsSinceEpoch(ms),
          end: DateTime.fromMillisecondsSinceEpoch(ms + durationMs),
          allDay: s.dateOnly,
          recurring: recurring,
          zoneApproximate: s.zone.approximate,
        ));
      }
    }

    out.sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : a.summary.compareTo(b.summary);
    });
    return IcsParseResult(out, _warnings.toList());
  }

  // ---- reading --------------------------------------------------------------

  List<_Comp> _readEvents(String text) {
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    // Unfold: a line break followed by a space or tab continues the line.
    final unfolded = text.replaceAll(RegExp(r'\r?\n[ \t]'), '');
    final events = <_Comp>[];
    final stack = <String>[];
    _Comp? current;

    for (final line in unfolded.split(RegExp(r'\r\n|\n|\r'))) {
      if (line.isEmpty) continue;
      final parsed = _parseLine(line);
      if (parsed == null) continue;
      final (name, params, value) = parsed;
      if (name == 'BEGIN') {
        final kind = value.toUpperCase();
        stack.add(kind);
        if (kind == 'VEVENT') current = _Comp();
      } else if (name == 'END') {
        final top = stack.isEmpty ? null : stack.removeLast();
        if (top == 'VEVENT' && current != null) {
          events.add(current);
          current = null;
        }
      } else if (current != null && stack.isNotEmpty && stack.last == 'VEVENT') {
        // Properties of nested components (VALARM) are ignored because
        // the top of the stack is then not VEVENT.
        current.add(name, _Prop(params, value));
      }
    }
    return events;
  }

  /// Splits "NAME;P1=a;P2="b:c":value" without tripping on quoted colons.
  (String, Map<String, String>, String)? _parseLine(String line) {
    var inQuote = false;
    var colon = -1;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        inQuote = !inQuote;
      } else if (ch == ':' && !inQuote) {
        colon = i;
        break;
      }
    }
    if (colon < 0) return null;
    final head = line.substring(0, colon);
    final value = line.substring(colon + 1);

    final parts = <String>[];
    var buf = StringBuffer();
    inQuote = false;
    for (var i = 0; i < head.length; i++) {
      final ch = head[i];
      if (ch == '"') inQuote = !inQuote;
      if (ch == ';' && !inQuote) {
        parts.add(buf.toString());
        buf = StringBuffer();
      } else {
        buf.write(ch);
      }
    }
    parts.add(buf.toString());

    final params = <String, String>{};
    for (final p in parts.skip(1)) {
      final eq = p.indexOf('=');
      if (eq < 0) continue;
      var v = p.substring(eq + 1);
      if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
        v = v.substring(1, v.length - 1);
      }
      params[p.substring(0, eq).toUpperCase()] = v;
    }
    return (parts.first.toUpperCase(), params, value);
  }

  String _unescape(String s) => s
      .replaceAll(RegExp(r'\\[nN]'), ' ')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\\', '\\');

  // ---- time -----------------------------------------------------------------

  _Zone _zoneFor(String tzid) => _zones.putIfAbsent(tzid, () {
        _ensureTimeZones();
        final trimmed = tzid.trim();
        final candidates = <String>[trimmed];
        final mapped = _windowsZones[trimmed];
        if (mapped != null) candidates.add(mapped);
        // Old-style ids like "/mozilla.org/20050126_1/America/New_York":
        // try the trailing segments.
        final segs = trimmed.split('/').where((s) => s.isNotEmpty).toList();
        for (var i = 1; i < segs.length; i++) {
          candidates.add(segs.sublist(i).join('/'));
        }
        for (final id in candidates) {
          try {
            return _Zone.named(tz.getLocation(id));
          } catch (_) {
            // try the next candidate
          }
        }
        _warnings.add('Unknown time zone "$tzid": assumed this device\'s zone.');
        return const _Zone.floating(approximate: true);
      });

  _When? _when(_Prop? p, _Zone fallback) =>
      p == null ? null : _whenFrom(p.value, p.params, fallback);

  _When? _whenFrom(String raw, Map<String, String> params, _Zone fallback) {
    final m = _dtRe.firstMatch(raw.trim());
    if (m == null) return null;
    final hasTime = m[4] != null;
    final naive = DateTime.utc(
      int.parse(m[1]!),
      int.parse(m[2]!),
      int.parse(m[3]!),
      hasTime ? int.parse(m[4]!) : 0,
      hasTime ? int.parse(m[5]!) : 0,
      int.parse(m[6] ?? '0'),
    );
    final dateOnly = !hasTime || params['VALUE']?.toUpperCase() == 'DATE';
    final _Zone zone;
    if (m[7] != null) {
      zone = const _Zone.utc();
    } else if (params['TZID'] != null) {
      zone = _zoneFor(params['TZID']!);
    } else {
      zone = fallback;
    }
    return _When(naive, zone, dateOnly);
  }

  /// Wall-clock [naive] in [zone] -> milliseconds since the epoch.
  int _instant(DateTime naive, _Zone zone) {
    if (zone.utc) return naive.millisecondsSinceEpoch;
    final loc = zone.loc;
    if (loc != null) {
      return tz.TZDateTime(loc, naive.year, naive.month, naive.day, naive.hour,
              naive.minute, naive.second)
          .millisecondsSinceEpoch;
    }
    // Floating: the device's own zone.
    return DateTime(naive.year, naive.month, naive.day, naive.hour,
            naive.minute, naive.second)
        .millisecondsSinceEpoch;
  }

  int? _endMs(_Comp c, _When s, int startMs, String summary) {
    final dtend = c.first('DTEND');
    if (dtend != null) {
      final e = _whenFrom(dtend.value, dtend.params, s.zone);
      return e == null ? null : _instant(e.naive, e.zone);
    }
    final dur = c.first('DURATION');
    if (dur != null) {
      final d = _parseDuration(dur.value);
      return d == null ? null : startMs + d.inMilliseconds;
    }
    if (s.dateOnly) {
      return _instant(s.naive.add(const Duration(days: 1)), s.zone);
    }
    return null;
  }

  Duration? _parseDuration(String v) {
    final m = _durRe.firstMatch(v.trim());
    if (m == null) return null;
    int n(int i) => int.parse(m[i] ?? '0');
    final d = Duration(
      days: n(2) * 7 + n(3),
      hours: n(4),
      minutes: n(5),
      seconds: n(6),
    );
    return m[1] == '-' ? -d : d;
  }

  // ---- recurrence -----------------------------------------------------------

  /// Returns start instants (ms) of occurrences, in order. Occurrences that
  /// begin before [keepAfterMs] are counted (for COUNT) but not returned.
  List<int> _expand(String rrule, _When s, int keepAfterMs, String summary) {
    final rule = <String, String>{};
    for (final part in rrule.split(';')) {
      final eq = part.indexOf('=');
      if (eq > 0) {
        rule[part.substring(0, eq).trim().toUpperCase()] =
            part.substring(eq + 1).trim().toUpperCase();
      }
    }

    for (final k in const [
      'BYSETPOS', 'BYWEEKNO', 'BYYEARDAY', 'BYHOUR', 'BYMINUTE', 'BYSECOND'
    ]) {
      if (rule.containsKey(k)) {
        _warnings.add('"$summary": repeat rule part $k is not supported, '
            'so some occurrences may be wrong or missing.');
      }
    }

    final freq = rule['FREQ'];
    final interval = (int.tryParse(rule['INTERVAL'] ?? '') ?? 1).clamp(1, 1000).toInt();
    final count = int.tryParse(rule['COUNT'] ?? '');
    final byDay = _parseByDay(rule['BYDAY']);

    int? ruleUntilMs;
    final untilRaw = rule['UNTIL'];
    if (untilRaw != null) {
      final w = _whenFrom(untilRaw, const {}, s.zone);
      if (w != null) {
        final end = w.dateOnly
            ? w.naive.add(const Duration(hours: 23, minutes: 59, seconds: 59))
            : w.naive;
        ruleUntilMs = _instant(end, w.zone);
      }
    }

    final Iterable<DateTime> candidates;
    switch (freq) {
      case 'DAILY':
        candidates = _daily(s.naive, interval, byDay);
      case 'WEEKLY':
        candidates = _weekly(s.naive, interval, byDay);
      case 'MONTHLY':
        candidates = _monthly(s.naive, interval, byDay, rule['BYMONTHDAY']);
      case 'YEARLY':
        if (byDay.isNotEmpty) {
          _warnings.add('"$summary": yearly BYDAY is not supported; '
              'using the same date each year.');
        }
        candidates =
            _yearly(s.naive, interval, rule['BYMONTH'], rule['BYMONTHDAY']);
      default:
        _warnings.add('"$summary": repeat frequency ${freq ?? '?'} is not '
            'supported; only the first occurrence was imported.');
        return [_instant(s.naive, s.zone)];
    }

    final result = <int>[];
    var produced = 0;
    for (final naive in candidates) {
      final ms = _instant(naive, s.zone);
      if (ms > untilMs) break;
      if (ruleUntilMs != null && ms > ruleUntilMs) break;
      produced++;
      if (ms >= keepAfterMs) result.add(ms);
      if (count != null && produced >= count) break;
      if (result.length >= 1000) break;
    }
    return result;
  }

  List<_ByDay> _parseByDay(String? v) {
    if (v == null || v.isEmpty) return const [];
    final out = <_ByDay>[];
    for (final tok in v.split(',')) {
      final m = _byDayRe.firstMatch(tok.trim());
      if (m == null) continue;
      out.add((ord: int.tryParse(m[1] ?? '') ?? 0, wd: _weekdays[m[2]]!));
    }
    return out;
  }

  List<int> _intList(String? v) => v == null
      ? const []
      : v.split(',').map((e) => int.tryParse(e.trim())).whereType<int>().toList();

  // Candidate generators work on naive wall-clock DateTimes (typed UTC) so
  // that adding days never lands in a DST gap. Each is lazy and bounded.

  Iterable<DateTime> _daily(
      DateTime start, int interval, List<_ByDay> byDay) sync* {
    for (var i = 0; i < 40000; i++) {
      final d = start.add(Duration(days: i * interval));
      if (byDay.isNotEmpty && !byDay.any((b) => b.wd == d.weekday)) continue;
      yield d;
    }
  }

  Iterable<DateTime> _weekly(
      DateTime start, int interval, List<_ByDay> byDay) sync* {
    final days = byDay.isEmpty
        ? [start.weekday]
        : (byDay.map((b) => b.wd).toSet().toList()..sort());
    final weekStart = start.subtract(Duration(days: start.weekday - 1)); // Monday
    for (var w = 0; w < 6000; w++) {
      final base = weekStart.add(Duration(days: w * interval * 7));
      for (final wd in days) {
        final d = base.add(Duration(days: wd - 1));
        if (d.isBefore(start)) continue;
        yield d;
      }
    }
  }

  Iterable<DateTime> _monthly(DateTime start, int interval, List<_ByDay> byDay,
      String? byMonthDay) sync* {
    final monthDays = _intList(byMonthDay);
    for (var i = 0; i < 3000; i++) {
      final m0 = start.month - 1 + i * interval;
      final y = start.year + m0 ~/ 12;
      final m = m0 % 12 + 1;
      final dim = DateTime.utc(y, m + 1, 0).day;

      final days = <int>{};
      if (byDay.isNotEmpty) {
        for (final b in byDay) {
          days.addAll(_weekdayDays(y, m, dim, b.ord, b.wd));
        }
      } else if (monthDays.isEmpty) {
        days.add(start.day);
      } else {
        for (final d in monthDays) {
          days.add(d > 0 ? d : dim + 1 + d);
        }
      }
      final sorted = days.where((d) => d >= 1 && d <= dim).toList()..sort();
      for (final d in sorted) {
        final c = DateTime.utc(y, m, d, start.hour, start.minute, start.second);
        if (c.isBefore(start)) continue;
        yield c;
      }
    }
  }

  /// Days of month [m] that are weekday [wd]; [ord] picks the nth (1 = first,
  /// -1 = last), or all of them when 0.
  List<int> _weekdayDays(int y, int m, int dim, int ord, int wd) {
    final firstWd = DateTime.utc(y, m, 1).weekday;
    final firstMatch = 1 + (wd - firstWd) % 7;
    final all = [for (var d = firstMatch; d <= dim; d += 7) d];
    if (ord == 0) return all;
    if (ord > 0) return ord <= all.length ? [all[ord - 1]] : const [];
    final idx = all.length + ord;
    return idx >= 0 ? [all[idx]] : const [];
  }

  Iterable<DateTime> _yearly(DateTime start, int interval, String? byMonth,
      String? byMonthDay) sync* {
    final months = _intList(byMonth);
    final monthDays = _intList(byMonthDay);
    final m = months.isEmpty ? start.month : months.first;
    final d = monthDays.isEmpty ? start.day : monthDays.first;
    for (var i = 0; i < 500; i++) {
      final c = DateTime.utc(
          start.year + i * interval, m, d, start.hour, start.minute, start.second);
      if (c.month != m) continue; // e.g. Feb 29 in a non-leap year
      if (c.isBefore(start)) continue;
      yield c;
    }
  }
}
