#!/bin/sh
# Re-creates the android/ and ios/ runner projects, then sets the
# user-visible app name. Change ORG to your own reverse-domain.
ORG=com.darwinsys
flutter create --platforms=android,ios --org "$ORG" --project-name meeting_silence . || exit 1

# Home-screen label
sed -i.bak 's/android:label="[^"]*"/android:label="MeetingSilence"/' android/app/src/main/AndroidManifest.xml && rm -f android/app/src/main/AndroidManifest.xml.bak
if [ -f ios/Runner/Info.plist ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName MeetingSilence" ios/Runner/Info.plist 2>/dev/null \
  || sed -i.bak 's#\(<key>CFBundleDisplayName</key>[[:space:]]*<string>\)[^<]*#\1MeetingSilence#' ios/Runner/Info.plist
  rm -f ios/Runner/Info.plist.bak
fi
