#!/bin/bash
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
mkdir -p private
xcrun swiftc Mac/Presence.swift Mac/Preferences.swift Mac/Test.swift -o private/test
private/test
xcrun swiftc -D TESTING Mac/Serial.swift Mac/Accessories/Device.swift Tests/main.swift -o private/keyboard-test
private/keyboard-test
xcrun swiftc Mac/Layout.swift Tests/Placement.swift -o private/placement-test
private/placement-test
xcrun swiftc Mac/Serial.swift Mac/Accessories/{Device,Link,Remap}.swift Tests/RemapTest.swift -o private/map-test
private/map-test
xcrun swiftc Mac/WorkHours.swift Tests/WorkHoursTest.swift -o private/hours
private/hours
xcrun swiftc Mac/WorkHours.swift Mac/ScreenNotice.swift Tests/ScreenNoticeTest.swift -o private/notice-test
private/notice-test
xcrun swiftc Link/Desk.swift Tests/PhoneLink.swift -o private/PhoneLinkTest
private/PhoneLinkTest
xcrun swiftc Link/Desk.swift Phone/ReportData.swift Tests/ReportTest.swift -o private/ReportTest
private/ReportTest

xcrun swiftc Link/Desk.swift Mac/Preferences.swift Mac/Presence.swift Mac/SignalTrace.swift Tests/InsightTest.swift -o private/insight-test
private/insight-test
