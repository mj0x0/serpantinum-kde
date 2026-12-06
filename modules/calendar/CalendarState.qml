// CalendarState — open/closed state for the calendar/weather control-center,
// toggled from the TopBar clock (direct call, same instance) or via IPC.
pragma Singleton
import "../popups"
import "../../services/settings"

import QtQuick
import Quickshell

Singleton {
    // Two styles, two registry rows: each keeps its own size, anchor and component cache.
    readonly property string key: ShellSettings.value("calendar.style", "dashboard") === "dashboard" ? "calendarDash" : "calendar"

    readonly property bool open: Popups.current === key
    function toggle() { Popups.toggle(key) }
    function show()   { Popups.show(key) }
    function hide()   { Popups.hideIf(key) }
}
