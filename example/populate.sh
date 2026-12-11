#!/bin/sh
# Re-creates the android/ and ios/ runner projects, then sets the
# user-visible app name and (iOS) declares that the app can open calendar
# files. Change ORG to your own reverse-domain.
ORG=com.darwinsys
flutter create --platforms=android,ios --org "$ORG" --project-name meeting_silence . || exit 1

# Android home-screen label. (Receiving shared .ics files needs nothing here:
# the plugin's own manifest declares the share/open handlers.)
sed -i.bak 's/android:label="[^"]*"/android:label="MeetingSilence"/' android/app/src/main/AndroidManifest.xml && rm -f android/app/src/main/AndroidManifest.xml.bak

# iOS: display name + "Open in MeetingSilence" for calendar files.
if [ -f ios/Runner/Info.plist ]; then
  python3 - <<'PY'
import plistlib
path = 'ios/Runner/Info.plist'
with open(path, 'rb') as f:
    d = plistlib.load(f)
d['CFBundleDisplayName'] = 'MeetingSilence'
d['CFBundleDocumentTypes'] = [{
    'CFBundleTypeName': 'iCalendar event',
    'CFBundleTypeRole': 'Viewer',
    'LSHandlerRank': 'Alternate',
    'LSItemContentTypes': ['public.calendar-event', 'com.apple.ical.ics'],
}]
with open(path, 'wb') as f:
    plistlib.dump(d, f)
PY
fi
