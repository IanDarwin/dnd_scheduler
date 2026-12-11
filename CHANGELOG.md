## 0.3.0

- Adds `parseIcs()`: turns iCalendar (.ics) text into upcoming meetings,
  including time zones, repeating meetings, exceptions and cancellations.
- Adds `DndScheduler.incomingCalendars` / `takeIncomingCalendar()` to receive
  calendar files shared to or opened with the app (Android: Share / Open with,
  no app manifest changes; iOS: Open in / Copy to, needs the document type in
  Info.plist).
- New dependency: `timezone`.
- Example app (renamed MeetingSilence): "Set a Quiet Time" picker and an
  import screen.

## 0.2.0

- Migrates to built-in Kotlin (removes the Kotlin Gradle Plugin and the
  `buildscript` classpath; uses `kotlin.compilerOptions`).
- Raises the minimum supported SDK to Flutter 3.44 / Dart 3.12.
- Raises the Java/JVM target from 1.8 to 17.

## 0.1.0

- Initial release.
