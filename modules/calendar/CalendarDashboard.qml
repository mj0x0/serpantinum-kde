// serpantinum v2's calendar dashboard (calendar/CalendarPopup.qml), built by PopupHost
// under the registry name calendarDash. Our own CalendarPopup.qml is the other style;
// Settings -> Calendar -> Style picks between them. Ported verbatim except where the
// house idioms differ - see the hand-off notes in the PR, not here.
import "../../services/bar"
import "../../services/layout" as LayoutSvc
import "../../services/reusables"
import "../../services/settings"
import "../../services/shims"
import "../widgets"
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window
import Quickshell
import Quickshell.Io

Item {
    id: window
    visible: true
    focus: true

    property bool _destroyed: false
    Component.onDestruction: _destroyed = true

    // Qualified: the shims Scaler singleton shadows this type under the plain import.
    LayoutSvc.Scaler { id: scaler; currentWidth: Screen.width; currentHeight: Screen.height }
    readonly property real sf: scaler.baseScale

    function s(val) {
        return scaler.s(val);
    }

    readonly property bool vertical: BarState.isVertical

    implicitWidth: vertical ? window.s(380) : window.s(1080)
    implicitHeight: vertical ? window.s(980) : window.s(420)

    // PopupHost sizes the card from these; a tall side card must still clear the screen.
    readonly property real targetMasterWidth: window.implicitWidth
    readonly property real targetMasterHeight: Math.min(window.implicitHeight, Screen.height - window.s(80))

    readonly property real panelRadius: Math.min(ThemeBackend.borderRadius, window.s(28))
    readonly property real calendarCardRadius: Math.min(ThemeBackend.borderRadius, window.s(26))
    readonly property real calendarNavRadius: Math.max(window.s(8), calendarCardRadius - window.s(12))
    // Plain base: the host's surface field applies ui.opacity, so fading here would double it.
    property color backgroundColor: ThemeBackend.base
    property string attachEdge: ""
    // From PopupHost: which ends of the attached side rest on the bar; the host's surface field paints the body.
    property bool attachFlatStart: true
    property bool attachFlatEnd: true
    readonly property real attachRadius: panelRadius
    property real cornerTopLeft: ((attachEdge === "top" || attachEdge === "left") && window.attachFlatStart) ? 0 : panelRadius
    property real cornerTopRight: ((attachEdge === "top" && window.attachFlatEnd) || (attachEdge === "right" && window.attachFlatStart)) ? 0 : panelRadius
    property real cornerBottomLeft: ((attachEdge === "bottom" && window.attachFlatStart) || (attachEdge === "left" && window.attachFlatEnd)) ? 0 : panelRadius
    property real cornerBottomRight: ((attachEdge === "bottom" || attachEdge === "right") && window.attachFlatEnd) ? 0 : panelRadius

    Shortcut {
        sequence: "Left"
        enabled: window.visible
        onActivated: {
            if (bodyLoader.item && bodyLoader.item.calendarHovered) {
                window.setMonthOffset(window.targetMonthOffset - 1);
            } else {
                window.setWeatherView(window.targetWeatherView - 1);
            }
        }
    }

    Shortcut {
        sequence: "Right"
        enabled: window.visible
        onActivated: {
            if (bodyLoader.item && bodyLoader.item.calendarHovered) {
                window.setMonthOffset(window.targetMonthOffset + 1);
            } else {
                window.setWeatherView(window.targetWeatherView + 1);
            }
        }
    }

    // calendar.weekStart; upstream hardcodes Monday-first.
    readonly property int weekStartDay: {
        var v = ShellSettings.value("calendar.weekStart", "locale");
        if (typeof v === "number") return ((v % 7) + 7) % 7;
        var t = ("" + v).toLowerCase();
        if (t === "sunday") return 0;
        if (t === "monday") return 1;
        return Qt.locale().firstDayOfWeek;
    }

    readonly property var weekDayNames: {
        var base = [I18n.t("calendar.days.su"), I18n.t("calendar.days.mo"), I18n.t("calendar.days.tu"),
                    I18n.t("calendar.days.we"), I18n.t("calendar.days.th"), I18n.t("calendar.days.fr"),
                    I18n.t("calendar.days.sa")];
        var out = [];
        for (let i = 0; i < 7; i++) out.push(base[(window.weekStartDay + i) % 7]);
        return out;
    }

    property int currentHour: DateTime.now.getHours()
    property int currentMinute: DateTime.now.getMinutes()
    property int gridDay: -1
    property int todayCellIndex: -1
    property date todayMidday: new Date()

    function syncClockParts() {
        let n = DateTime.now;
        let h = n.getHours();
        let m = n.getMinutes();
        if (h !== window.currentHour) window.currentHour = h;
        if (m !== window.currentMinute) window.currentMinute = m;
    }

    readonly property color timeColor: {
        let h = window.currentHour;
        if (h >= 5 && h < 12) return ThemeBackend.peach;
        if (h >= 12 && h < 17) return ThemeBackend.sapphire;
        if (h >= 17 && h < 21) return ThemeBackend.mauve;
        return ThemeBackend.blue;
    }

    readonly property color timeAccent: {
        let h = window.currentHour;
        if (h >= 5 && h < 12) return ThemeBackend.yellow;
        if (h >= 12 && h < 17) return ThemeBackend.teal;
        if (h >= 17 && h < 21) return ThemeBackend.pink;
        return ThemeBackend.mauve;
    }

    readonly property color textAccent: Qt.tint(window.timeAccent, Qt.alpha(ThemeBackend.text, 0.35))

    property bool startupComplete: false
    property real introAmbient: 0
    property real introClock: 0
    property real introCalendar: 0
    property real introWeather: 0

    function resetState() {
        window.hoverDayIndex = -1;
        introAnim.stop();
        dayFadeAnim.stop();
        calendarTransitionAnim.stop();
        pulseReset.stop();
        secondPulse = 1.0;
        startupComplete = false;
        introAmbient = 0;
        introClock = 0;
        introCalendar = 0;
        introWeather = 0;
        dayOpacity = 1.0;
        dayOffset = 0.0;
        calendarContentOpacity = 1.0;
        calendarContentOffset = 0.0;
    }

    // Midday, so a DST shift cannot move the day.
    function syncToday() {
        let d = new Date(DateTime.now.getTime());
        d.setHours(12, 0, 0, 0);
        window.todayMidday = d;
    }

    function restartOpen() {
        resetState();
        syncClockParts();
        forceActiveFocus();
        window.gridDay = DateTime.now.getDate();
        window.syncToday();
        updateCalendarGrid();
        weatherPoller.running = true;
        introAnim.restart();
    }

    onVisibleChanged: {
        if (visible) {
            restartOpen();
        } else {
            resetState();
            Qt.callLater(function() {
                if (!window._destroyed && !window.visible) gc();
            });
        }
    }

    SequentialAnimation {
        id: introAnim

        ParallelAnimation {
            SequentialAnimation {
                PauseAnimation { duration: 40 }
                NumberAnimation { target: window; property: "introAmbient"; from: 0; to: 1.0; duration: 560; easing.type: Easing.OutSine }
            }

            SequentialAnimation {
                PauseAnimation { duration: 60 }
                NumberAnimation { target: window; property: "introClock"; from: 0; to: 1.0; duration: 520; easing.type: Easing.OutBack; easing.overshoot: 1.15 }
            }

            SequentialAnimation {
                PauseAnimation { duration: 120 }
                NumberAnimation { target: window; property: "introCalendar"; from: 0; to: 1.0; duration: 460; easing.type: Easing.OutQuint }
            }

            SequentialAnimation {
                PauseAnimation { duration: 120 }
                NumberAnimation { target: window; property: "introWeather"; from: 0; to: 1.0; duration: 460; easing.type: Easing.OutQuint }
            }
        }
        ScriptAction { script: window.startupComplete = true }
    }

    property real secondPulse: 1.0
    NumberAnimation on secondPulse {
        id: pulseReset
        to: 1.0; duration: 600; easing.type: Easing.OutQuint; running: false
    }

    Connections {
        target: DateTime
        enabled: window.visible
        function onNowChanged() {
            window.syncClockParts();
            window.secondPulse = 1.02;
            pulseReset.start();

            let day = DateTime.now.getDate();
            if (day !== window.gridDay) {
                window.gridDay = day;
                window.syncToday();
                window.updateCalendarGrid();
            }
        }
    }

    readonly property string scriptsDir: ("" + Quickshell.shellDir).replace(/^file:\/\//, "") + "/helpers"

    // KHolidays data is compiled into the library, so helpers/kholidays/khdump dumps it as JSON.
    readonly property string khdumpPath: window.scriptsDir + "/kholidays/khdump"
    // Shared with the orbital style, which owns this file and its picker.
    readonly property string regionFile: Quickshell.env("HOME") + "/.config/quickshell/calendar-region"
    property string holidayRegion: "il_en-us"
    property var holidaysByDay: ({})
    property int hoverDayIndex: -1

    Process {
        id: regionLoader
        running: true
        command: ["sh", "-c", "cat \"$1\" 2>/dev/null || echo ''", "_", window.regionFile]
        stdout: StdioCollector {
            onStreamFinished: {
                let v = (this.text || "").trim();
                if (v !== "" && v !== window.holidayRegion) {
                    window.holidayRegion = v;
                    window.updateCalendarGrid();
                }
            }
        }
    }

    Process {
        id: holidayFetcher
        stdout: StdioCollector {
            onStreamFinished: {
                let byDay = ({});
                try {
                    let arr = JSON.parse((this.text || "").trim() || "[]");
                    for (let i = 0; i < arr.length; i++) {
                        let d = parseInt(("" + arr[i].date).split("-")[2], 10);
                        if (!byDay[d]) byDay[d] = [];
                        byDay[d].push(arr[i].name);
                    }
                } catch (e) { /* leave empty - the grid still works */ }
                window.holidaysByDay = byDay;
            }
        }
    }

    function fetchHolidays(year, month0) {
        let ym = year + "-" + (month0 + 1 < 10 ? "0" : "") + (month0 + 1);
        let astro = ShellSettings.value("calendar.astro", false) === true;
        holidayFetcher.command = ["sh", "-c",
            "[ -x \"$1\" ] && \"$1\" --month \"$2\" \"$3\" $4 || echo '[]'",
            "_", window.khdumpPath, window.holidayRegion, ym,
            astro ? "--moon" : "--no-astro"];
        holidayFetcher.running = false;
        holidayFetcher.running = true;
    }

    property var weatherData: null

    Process {
        id: weatherPoller
        command: ["bash", window.scriptsDir + "/weather.sh", "--json"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let txt = this.text.trim();
                if (txt !== "") {
                    try { window.weatherData = JSON.parse(txt); } catch(e) {}
                }
            }
        }
    }

    Timer {
        interval: 150000
        running: true; repeat: true
        onTriggered: weatherPoller.running = true
    }

    readonly property var forecastList: weatherData && weatherData.forecast ? weatherData.forecast : []
    readonly property bool offline: !!(weatherData && weatherData.offline)

    property int weatherView: 0
    property int targetWeatherView: 0
    property real dayOpacity: 1.0
    property real dayOffset: 0.0
    property int dayAnimDirection: 1

    // The day the weather column shows: forecast[i] is today + i days.
    readonly property date selectedDate: {
        let d = new Date(window.todayMidday.getTime());
        d.setDate(d.getDate() + window.targetWeatherView);
        return d;
    }

    readonly property var dayData: forecastList[weatherView] || null
    readonly property var targetDayData: forecastList[targetWeatherView] || null
    readonly property var todayData: forecastList[0] || null

    property real targetTemp: {
        if (!window.weatherData || window.offline) return 0;
        if (window.targetWeatherView === 0 && window.weatherData.current_temp !== undefined) {
            return Number(window.weatherData.current_temp);
        }
        if (window.targetDayData) return Number(window.targetDayData.max);
        return 0;
    }

    property real displayedTemp: targetTemp

    Behavior on displayedTemp {
        enabled: window.visible
        NumberAnimation {
            id: tempAnim
            duration: 800
            easing.type: Easing.OutQuart
        }
    }

    property bool isTempAnimating: tempAnim.running
    property color tempGlowColor: {
        if (!isTempAnimating || !window.startupComplete) return ThemeBackend.text;
        if (window.targetTemp > window.displayedTemp) return ThemeBackend.red;
        if (window.targetTemp < window.displayedTemp) return ThemeBackend.blue;
        return ThemeBackend.text;
    }

    readonly property string heroIcon: {
        if (!window.weatherData) return "";
        if (window.weatherView === 0 && window.weatherData.current_icon) return window.weatherData.current_icon;
        return window.dayData ? window.dayData.icon : "";
    }

    // weather.sh emits a palette role per condition; unknown or missing falls back.
    function toneColor(tone) { return (tone && ThemeBackend[tone] !== undefined) ? ThemeBackend[tone] : ThemeBackend.text; }

    readonly property color heroHex: {
        if (!window.weatherData) return ThemeBackend.mauve;
        if (window.weatherView === 0 && window.weatherData.current_tone) return window.toneColor(window.weatherData.current_tone);
        return window.dayData && window.dayData.tone ? window.toneColor(window.dayData.tone) : ThemeBackend.mauve;
    }

    readonly property string cityName: (typeof Location !== "undefined" && Location.city && Location.city !== "") ? Location.city : (window.weatherData && window.weatherData.city ? window.weatherData.city : "")

    readonly property int hourCount: window.vertical ? 6 : 8

    readonly property var stripDays: window.forecastList.slice(0, 5)
    readonly property var stripSlots: {
        let out = [];
        let days = window.stripDays;
        for (let i = 0; i < days.length; i++) {
            let hr = days[i].hourly;
            if (!hr) continue;
            let lim = Math.min(8, hr.length);
            for (let j = 0; j < lim; j++) out.push(hr[j]);
        }
        return out;
    }
    readonly property var stripDayStarts: {
        let starts = [];
        let n = 0;
        let days = window.stripDays;
        for (let i = 0; i < days.length; i++) {
            starts.push(n);
            n += Math.min(8, (days[i].hourly || []).length);
        }
        return starts;
    }
    readonly property int liveHourIndex: {
        let day0 = window.stripDays.length > 0 && window.stripDays[0].hourly ? window.stripDays[0].hourly : null;
        if (!day0 || day0.length === 0) return -1;
        let lim = Math.min(8, day0.length);
        let ch = window.currentHour;
        let bestIdx = 0;
        let minDiff = 999;
        for (let i = 0; i < lim; i++) {
            let c = window.parseClock(day0[i].time);
            let diff = Math.abs((c ? c.h : 0) - ch);
            if (diff < minDiff) {
                minDiff = diff;
                bestIdx = i;
            }
        }
        return bestIdx;
    }
    readonly property int stripStart: {
        let t = window.targetWeatherView;
        let base = window.stripDayStarts[t] !== undefined ? window.stripDayStarts[t] : 0;
        let start = t === 0 ? Math.max(0, window.liveHourIndex - 1) : base;
        return Math.max(0, Math.min(start, window.stripSlots.length - window.hourCount));
    }

    property real stripPos: stripStart
    Behavior on stripPos {
        enabled: window.visible
        NumberAnimation { duration: 650; easing.type: Easing.OutCubic }
    }
    onStripPosChanged: {
        if (ThemeBackend.liquidGlass && bodyLoader.item) bodyLoader.item.pokeGlass();
    }
    readonly property real focusStrength: Math.max(0, Math.min(1, 1 - window.stripPos / Math.max(1, window.stripDayStarts[1] || 8)))
    readonly property real stripSpin: Math.max(-28, Math.min(28, (window.stripStart - window.stripPos) * 9))

    function parseClock(str) {
        if (!str) return null;
        let clockPart = String(str).trim().split(" ");
        clockPart = clockPart.length > 1 && clockPart[0].indexOf("-") !== -1 ? clockPart[1] : clockPart[0];
        let p = clockPart.split(":");
        let h = parseInt(p[0]);
        let m = parseInt(p[1] || "0");
        if (isNaN(h) || isNaN(m)) return null;
        return { h: h, m: m };
    }

    function fmtClock(str) {
        let c = window.parseClock(str);
        if (!c) return "";
        return DateTime.format(DateTime.timeFormat.replace(/[:.]s{1,2}/, ""), new Date(2000, 0, 1, c.h, c.m));
    }

    function clockMinutes(str) {
        let c = window.parseClock(str);
        return c ? c.h * 60 + c.m : -1;
    }

    readonly property real sunriseMin: window.todayData ? window.clockMinutes(window.todayData.sunrise) : -1
    readonly property real sunsetMin: window.todayData ? window.clockMinutes(window.todayData.sunset) : -1
    readonly property bool hasSun: !window.offline && sunriseMin >= 0 && sunsetMin > sunriseMin

    readonly property real rangeMin: {
        let v = Infinity;
        for (let i = 0; i < window.forecastList.length; i++) {
            let n = Number(window.forecastList[i].min);
            if (!isNaN(n) && n < v) v = n;
        }
        return v;
    }

    readonly property real rangeMax: {
        let v = -Infinity;
        for (let i = 0; i < window.forecastList.length; i++) {
            let n = Number(window.forecastList[i].max);
            if (!isNaN(n) && n > v) v = n;
        }
        return v;
    }

    SequentialAnimation {
        id: dayFadeAnim
        ParallelAnimation {
            NumberAnimation { target: window; property: "dayOpacity"; to: 0.0; duration: 180; easing.type: Easing.InSine }
            NumberAnimation { target: window; property: "dayOffset"; to: -window.s(24) * window.dayAnimDirection; duration: 180; easing.type: Easing.InSine }
        }
        ScriptAction {
            script: {
                window.weatherView = window.targetWeatherView;
                window.dayOffset = window.s(24) * window.dayAnimDirection;
            }
        }
        ParallelAnimation {
            NumberAnimation { target: window; property: "dayOpacity"; to: 1.0; duration: 320; easing.type: Easing.OutQuart }
            NumberAnimation { target: window; property: "dayOffset"; to: 0.0; duration: 320; easing.type: Easing.OutQuart }
        }
    }

    function setWeatherView(idx) {
        if (idx < 0 || idx > 4 || idx >= window.forecastList.length) return;
        if (idx === window.targetWeatherView) return;

        if (dayFadeAnim.running) {
            dayFadeAnim.stop();
            window.weatherView = window.targetWeatherView;
            window.dayOpacity = 1.0;
            window.dayOffset = 0.0;
        }

        window.dayAnimDirection = idx > window.weatherView ? 1 : -1;
        window.targetWeatherView = idx;
        dayFadeAnim.start();

        let sel = window.selectedDate;
        window.setMonthOffset((sel.getFullYear() - window.todayMidday.getFullYear()) * 12
                              + sel.getMonth() - window.todayMidday.getMonth());
    }

    function canSelectDay(dayOfMonth) {
        let offset = Math.round((new Date(window.gridYear, window.gridMonth, dayOfMonth, 12)
                                 - window.todayMidday) / 86400000);
        return offset >= 0 && offset <= 4;
    }

    // A clicked forecastable day moves the weather column, as the arrows do.
    function selectDay(dayOfMonth) {
        let offset = Math.round((new Date(window.gridYear, window.gridMonth, dayOfMonth, 12)
                                 - window.todayMidday) / 86400000);
        if (offset >= 0 && offset <= 4) window.setWeatherView(offset);
    }

    property int monthOffset: 0
    property int targetMonthOffset: 0
    property string targetMonthName: ""
    property int gridYear: 0
    property int gridMonth: 0
    readonly property bool selectedInGrid: window.gridYear === window.selectedDate.getFullYear()
                                           && window.gridMonth === window.selectedDate.getMonth()
    ListModel { id: calendarModel }

    property real calendarContentOpacity: 1.0
    property real calendarContentOffset: 0.0
    property int calendarAnimDirection: 1

    SequentialAnimation {
        id: calendarTransitionAnim
        ParallelAnimation {
            NumberAnimation { target: window; property: "calendarContentOpacity"; to: 0.0; duration: 250; easing.type: Easing.InSine }
            NumberAnimation { target: window; property: "calendarContentOffset"; to: -window.s(20) * calendarAnimDirection; duration: 250; easing.type: Easing.InSine }
        }
        ScriptAction {
            script: {
                window.monthOffset = window.targetMonthOffset;
                window.calendarContentOffset = window.s(20) * calendarAnimDirection;
            }
        }
        ParallelAnimation {
            NumberAnimation { target: window; property: "calendarContentOpacity"; to: 1.0; duration: 400; easing.type: Easing.OutQuart }
            NumberAnimation { target: window; property: "calendarContentOffset"; to: 0.0; duration: 400; easing.type: Easing.OutQuart }
        }
    }

    function setMonthOffset(newOffset) {
        if (newOffset === window.targetMonthOffset) return;

        if (calendarTransitionAnim.running) {
            calendarTransitionAnim.stop();
            window.monthOffset = window.targetMonthOffset;
            window.calendarContentOpacity = 1.0;
            window.calendarContentOffset = 0.0;
        }

        window.calendarAnimDirection = newOffset > window.targetMonthOffset ? 1 : -1;
        window.targetMonthOffset = newOffset;
        calendarTransitionAnim.start();
    }

    function updateCalendarGrid() {
        let d = new Date(DateTime.now.getTime());
        d.setDate(1);
        d.setMonth(d.getMonth() + window.monthOffset);

        let targetMonth = d.getMonth();
        let targetYear = d.getFullYear();
        window.gridYear = targetYear;
        window.gridMonth = targetMonth;
        window.fetchHolidays(targetYear, targetMonth);

        let actualToday = new Date();
        let isRealCurrentMonth = (actualToday.getMonth() === targetMonth && actualToday.getFullYear() === targetYear);
        let todayDate = actualToday.getDate();

        let monthLoc = Qt.locale(I18n.qtLocaleName);
        let monthName = monthLoc.standaloneMonthName(d.getMonth(), Locale.LongFormat);
        window.targetMonthName = monthName.charAt(0).toUpperCase() + monthName.slice(1) + " " + d.getFullYear();

        let firstDay = new Date(targetYear, targetMonth, 1).getDay();
        firstDay = ((firstDay - window.weekStartDay) % 7 + 7) % 7;

        let daysInMonth = new Date(targetYear, targetMonth + 1, 0).getDate();
        let daysInPrevMonth = new Date(targetYear, targetMonth, 0).getDate();

        let cells = [];
        let todayIdx = -1;
        for (let i = firstDay - 1; i >= 0; i--) {
            cells.push({ dayNum: (daysInPrevMonth - i).toString(), isCurrentMonth: false, isToday: false });
        }
        for (let i = 1; i <= daysInMonth; i++) {
            let isT = isRealCurrentMonth && i === todayDate;
            if (isT) todayIdx = cells.length;
            cells.push({ dayNum: i.toString(), isCurrentMonth: true, isToday: isT });
        }
        let remaining = 42 - cells.length;
        for (let i = 1; i <= remaining; i++) {
            cells.push({ dayNum: i.toString(), isCurrentMonth: false, isToday: false });
        }

        if (window.todayCellIndex !== todayIdx) window.todayCellIndex = todayIdx;

        if (calendarModel.count !== cells.length) {
            calendarModel.clear();
            for (let i = 0; i < cells.length; i++) calendarModel.append(cells[i]);
            return;
        }
        for (let i = 0; i < cells.length; i++) {
            let c = cells[i];
            let cur = calendarModel.get(i);
            if (cur.dayNum !== c.dayNum) calendarModel.setProperty(i, "dayNum", c.dayNum);
            if (cur.isCurrentMonth !== c.isCurrentMonth) calendarModel.setProperty(i, "isCurrentMonth", c.isCurrentMonth);
            if (cur.isToday !== c.isToday) calendarModel.setProperty(i, "isToday", c.isToday);
        }
    }

    onMonthOffsetChanged: updateCalendarGrid()

    Component.onCompleted: {
        if (visible) {
            restartOpen();
        }
    }

    component Blob: Rectangle {
        id: blob
        property real fx: 0.5
        property real fy: 0.5
        property real sizeFactor: 0.5
        property real strength: 0.01
        property real rangeX: 0
        property real rangeY: 0
        property int period: 30000

        width: parent.width * sizeFactor
        height: width
        radius: width / 2
        x: parent.width * fx - width / 2
        y: parent.height * fy - height / 2
        opacity: strength * window.introAmbient
        visible: opacity > 0
        Behavior on color { ColorAnimation { duration: 1000 } }

        transform: Translate {
            SequentialAnimation on x {
                loops: Animation.Infinite
                running: window.visible && window.startupComplete
                NumberAnimation { from: blob.rangeX; to: -blob.rangeX; duration: blob.period; easing.type: Easing.InOutSine }
                NumberAnimation { from: -blob.rangeX; to: blob.rangeX; duration: blob.period; easing.type: Easing.InOutSine }
            }
            SequentialAnimation on y {
                loops: Animation.Infinite
                running: window.visible && window.startupComplete
                NumberAnimation { from: -blob.rangeY; to: blob.rangeY; duration: blob.period * 0.75; easing.type: Easing.InOutSine }
                NumberAnimation { from: blob.rangeY; to: -blob.rangeY; duration: blob.period * 0.75; easing.type: Easing.InOutSine }
            }
        }
    }

    Loader {
        id: bodyLoader
        anchors.fill: parent
        active: window.visible
        sourceComponent: bodyComp
    }

    Component {
        id: bodyComp

        Rectangle {
            id: bodyRoot
            readonly property bool calendarHovered: calHover.hovered
            readonly property int dayFontSize: window.s(11.5)
            function pokeGlass() {
                if (calendarGlass.backdrop) calendarGlass.backdrop.pokeTrack();
            }
            radius: window.panelRadius
            topLeftRadius: window.cornerTopLeft
            topRightRadius: window.cornerTopRight
            bottomLeftRadius: window.cornerBottomLeft
            bottomRightRadius: window.cornerBottomRight
            color: "transparent"
            clip: true

            Blob {
                fx: 0.75; fy: 0.3; sizeFactor: 0.5; strength: 0.012
                rangeX: window.s(260); rangeY: window.s(150); period: 30000
                color: window.heroHex
            }

            Blob {
                fx: 0.25; fy: 0.7; sizeFactor: 0.6; strength: 0.01
                rangeX: window.s(220); rangeY: window.s(180); period: 37500
                color: window.timeColor
            }

            Blob {
                fx: 0.5; fy: 0.5; sizeFactor: 0.45; strength: 0.007
                rangeX: window.s(300); rangeY: window.s(240); period: 25000
                color: window.timeAccent
            }

            Text {
                anchors.centerIn: parent
                text: window.heroIcon
                font.family: ThemeBackend.fontFamily
                font.pixelSize: window.s(400)
                color: window.heroHex
                opacity: 0.015 * window.introAmbient * window.dayOpacity
                visible: opacity > 0
                Behavior on color { ColorAnimation { duration: 1500 } }

                transform: [
                    Translate {
                        SequentialAnimation on y {
                            loops: Animation.Infinite
                            running: window.visible && window.startupComplete
                            NumberAnimation { to: -window.s(8); duration: 6000; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 0; duration: 6000; easing.type: Easing.InOutSine }
                        }
                    },
                    Translate { x: window.dayOffset * 2 }
                ]
            }


            Component {
                id: calDayPlainDelegate
                Rectangle {
                    id: dayCell
                    readonly property bool todayCell: isToday
                    readonly property bool isSelected: isCurrentMonth && window.selectedInGrid && parseInt(dayNum, 10) === window.selectedDate.getDate()
                    readonly property bool hovered: dayHover.hovered
                    readonly property var tipNames: isCurrentMonth ? window.holidaysByDay[parseInt(dayNum, 10)] : undefined
                    readonly property color accentColor: isSelected ? (Festive.decorations ? Festive.red : window.textAccent) : "transparent"
                    readonly property color displayTextColor: isSelected ? (Festive.decorations ? Festive.cream : ThemeBackend.base) : (isToday ? window.textAccent : (isCurrentMonth ? ThemeBackend.text : ThemeBackend.surface0))
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 1
                    z: todayCell && Festive.decorations ? 2 : 0
                    radius: window.s(5)
                    clip: true
                    color: hovered && isCurrentMonth && !isSelected ? Qt.alpha(ThemeBackend.surface2, 0.4)
                         : (hovered ? Qt.darker(accentColor, 1.14) : accentColor)
                    scale: hovered ? 1.015 : 1.0
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutQuint } }

                    HoverHandler {
                        id: dayHover
                        cursorShape: isCurrentMonth && window.canSelectDay(parseInt(dayNum, 10)) ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onHoveredChanged: {
                            if (hovered) window.hoverDayIndex = index;
                            else if (window.hoverDayIndex === index) window.hoverDayIndex = -1;
                        }
                    }

                    TapHandler {
                        onTapped: if (isCurrentMonth) window.selectDay(parseInt(dayNum, 10))
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.round((parent.width - width) / 2)
                        width: Math.min(Math.ceil(implicitWidth), Math.ceil(parent.width) + 2)
                        text: dayNum
                        font.family: ThemeBackend.fontFamily
                        font.weight: Font.Bold
                        font.pixelSize: bodyRoot.dayFontSize
                        color: dayCell.displayTextColor
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        visible: dayCell.tipNames !== undefined
                        width: window.s(4)
                        height: width
                        radius: width / 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: window.s(3)
                        color: dayCell.isSelected ? dayCell.displayTextColor : window.textAccent
                        opacity: 0.9
                    }
                }
            }

            Component {
                id: calDayGlassDelegate
                Rectangle {
                    id: dayCell
                    readonly property bool todayCell: isToday
                    readonly property bool isSelected: isCurrentMonth && window.selectedInGrid && parseInt(dayNum, 10) === window.selectedDate.getDate()
                    readonly property bool hovered: dayHover.hovered
                    readonly property var tipNames: isCurrentMonth ? window.holidaysByDay[parseInt(dayNum, 10)] : undefined
                    readonly property color accentColor: isSelected ? (Festive.decorations ? Festive.red : window.textAccent) : (!isCurrentMonth ? ThemeBackend.surface0 : "transparent")
                    readonly property bool needsGlass: isSelected || !isCurrentMonth
                    readonly property bool glassActive: dayGlassLoader.item !== null && dayGlassLoader.item.active
                    readonly property color rawTextColor: (isToday && !isSelected) ? window.textAccent : (isCurrentMonth ? ThemeBackend.text : ThemeBackend.subtext0)
                    readonly property color displayTextColor: (glassActive && (0.2126 * rawTextColor.r + 0.7152 * rawTextColor.g + 0.0722 * rawTextColor.b) < 0.5) ? ThemeBackend.text : rawTextColor
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 1
                    z: todayCell && Festive.decorations ? 2 : 0
                    radius: window.s(5)
                    clip: !glassActive
                    color: glassActive ? "transparent"
                         : (hovered && isCurrentMonth && !isSelected ? Qt.alpha(ThemeBackend.surface2, 0.4)
                         : (hovered ? Qt.darker(accentColor, 1.14) : accentColor))
                    scale: hovered ? 1.015 : 1.0
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutQuint } }

                    HoverHandler {
                        id: dayHover
                        cursorShape: isCurrentMonth && window.canSelectDay(parseInt(dayNum, 10)) ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onHoveredChanged: {
                            if (hovered) window.hoverDayIndex = index;
                            else if (window.hoverDayIndex === index) window.hoverDayIndex = -1;
                        }
                    }

                    TapHandler {
                        onTapped: if (isCurrentMonth) window.selectDay(parseInt(dayNum, 10))
                    }

                    Loader {
                        id: dayGlassLoader
                        anchors.fill: parent
                        active: dayCell.needsGlass
                        sourceComponent: dayCellGlassComp
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.round((parent.width - width) / 2)
                        width: Math.min(Math.ceil(implicitWidth), Math.ceil(parent.width) + 2)
                        text: dayNum
                        font.family: ThemeBackend.fontFamily
                        font.weight: Font.Bold
                        font.pixelSize: bodyRoot.dayFontSize
                        color: dayCell.displayTextColor
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        visible: dayCell.tipNames !== undefined
                        width: window.s(4)
                        height: width
                        radius: width / 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: window.s(3)
                        color: dayCell.isSelected ? dayCell.displayTextColor : window.textAccent
                        opacity: 0.9
                    }
                }
            }

            Component {
                id: dayCellGlassComp
                GlassFill {
                    readonly property Item cell: parent ? parent.parent : null
                    anchors.fill: parent
                    shadow: 1
                    radius: window.s(5)
                    press: cell && cell.hovered ? 0.25 : 0
                    Behavior on press { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                    tintColor: cell ? cell.accentColor : "transparent"
                    tintAmount: (cell && cell.hovered ? 0.42 : 0.3) * (cell && cell.isSelected ? 2.6 : 1.0)
                    Behavior on tintAmount { NumberAnimation { duration: 150 } }
                }
            }

            GridLayout {
                anchors.fill: parent
                anchors.margins: window.vertical ? window.s(20) : window.s(28)
                columns: window.vertical ? 1 : 3
                rowSpacing: window.s(16)
                columnSpacing: window.s(24)

                Rectangle {
                    id: calendarRect
                    Layout.row: window.vertical ? 2 : 0
                    Layout.column: 0
                    Layout.fillWidth: window.vertical
                    Layout.preferredWidth: window.s(270)
                    Layout.preferredHeight: window.vertical ? window.s(290) : window.s(330)
                    Layout.alignment: Qt.AlignVCenter
                    color: calendarGlass.active ? "transparent" : (Festive.decorations ? Qt.alpha(Qt.tint(ThemeBackend.surface0, Qt.rgba(Festive.green.r, Festive.green.g, Festive.green.b, 0.16)), 0.28) : Qt.alpha(ThemeBackend.surface0, 0.2))
                    radius: window.calendarCardRadius

                    opacity: window.introCalendar
                    transform: Translate { x: -window.s(40) * (1.0 - window.introCalendar) }

                    GlassFill {
                        id: calendarGlass
                        anchors.fill: parent
                        radius: parent.radius
                        tintColor: Festive.decorations ? Qt.tint(ThemeBackend.surface0, Qt.rgba(Festive.green.r, Festive.green.g, Festive.green.b, 0.16)) : ThemeBackend.surface0
                        tintAmount: 0.25
                    }

                    HoverHandler { id: calHover }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.topMargin: window.s(12)
                        anchors.bottomMargin: window.s(12)
                        anchors.leftMargin: window.s(14)
                        anchors.rightMargin: window.s(14)
                        spacing: 0

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.bottomMargin: window.s(12)
                            layoutDirection: I18n.layoutDirection

                            Item {
                                id: todayJumpSlot
                                Layout.preferredWidth: window.s(28)
                                Layout.preferredHeight: window.s(28)
                                opacity: window.targetMonthOffset !== 0 ? 1.0 : 0.0
                                visible: opacity > 0
                                Behavior on opacity { NumberAnimation { duration: 250 } }


                                IconButton {
                                    id: todayJumpBtn
                                    anchors.fill: parent
                                    size: window.s(28)
                                    cornerRadius: window.calendarNavRadius
                                    buttonIcon: "󰃭"
                                    iconFontSize: window.s(14)
                                    accentColor: Festive.decorations ? Qt.tint(ThemeBackend.surface0, Qt.rgba(Festive.red.r, Festive.red.g, Festive.red.b, 0.28)) : ThemeBackend.surface0
                                    textColor: Festive.decorations && isHoveredOrHighlighted ? Festive.gold : ThemeBackend.text
                                    onClicked: { if (window.targetMonthOffset !== 0) window.setMonthOffset(0) }
                                }

                            }

                            Item {
                                Layout.preferredWidth: window.s(28)
                                Layout.preferredHeight: window.s(28)


                                IconButton {
                                    id: prevMonthBtn
                                    anchors.fill: parent
                                    size: window.s(28)
                                    cornerRadius: window.calendarNavRadius
                                    buttonIcon: I18n.rtl ? "" : ""
                                    iconFontSize: window.s(14)
                                    accentColor: Festive.decorations ? Qt.tint(ThemeBackend.surface0, Qt.rgba(Festive.green.r, Festive.green.g, Festive.green.b, 0.24)) : ThemeBackend.surface0
                                    textColor: Festive.decorations && isHoveredOrHighlighted ? Festive.gold : ThemeBackend.text
                                    onClicked: window.setMonthOffset(window.targetMonthOffset - 1)
                                }

                            }

                            Text {
                                Layout.fillWidth: true
                                text: window.targetMonthName.toUpperCase()
                                font.family: ThemeBackend.fontFamily
                                font.weight: Font.Black
                                font.pixelSize: window.s(14)
                                fontSizeMode: Text.Fit
                                minimumPixelSize: window.s(8)
                                color: ThemeBackend.text
                                horizontalAlignment: Text.AlignHCenter

                                opacity: window.calendarContentOpacity
                                transform: Translate { x: window.calendarContentOffset }
                            }

                            Item {
                                Layout.preferredWidth: window.s(28)
                                Layout.preferredHeight: window.s(28)


                                IconButton {
                                    id: nextMonthBtn
                                    anchors.fill: parent
                                    size: window.s(28)
                                    cornerRadius: window.calendarNavRadius
                                    buttonIcon: I18n.rtl ? "" : ""
                                    iconFontSize: window.s(14)
                                    accentColor: Festive.decorations ? Qt.tint(ThemeBackend.surface0, Qt.rgba(Festive.green.r, Festive.green.g, Festive.green.b, 0.24)) : ThemeBackend.surface0
                                    textColor: Festive.decorations && isHoveredOrHighlighted ? Festive.gold : ThemeBackend.text
                                    onClicked: window.setMonthOffset(window.targetMonthOffset + 1)
                                }

                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.bottomMargin: window.s(4)
                            spacing: 0
                            layoutDirection: I18n.layoutDirection

                            Repeater {
                                model: window.weekDayNames
                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    text: modelData
                                    font.family: ThemeBackend.fontFamily
                                    font.weight: Font.Black
                                    font.pixelSize: window.s(11.5)
                                    color: ThemeBackend.overlay0
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }

                        Item {
                            id: calGridHost
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            opacity: window.calendarContentOpacity
                            transform: Translate { x: window.calendarContentOffset }

                            readonly property Item todayItem: (window.todayCellIndex >= 0 && window.todayCellIndex < calDayRepeater.count) ? calDayRepeater.itemAt(window.todayCellIndex) : null


                            GridLayout {
                                z: 1
                                anchors.fill: parent
                                columns: 7
                                rowSpacing: window.s(2)
                                columnSpacing: window.s(3)
                                layoutDirection: I18n.layoutDirection

                                Repeater {
                                    id: calDayRepeater
                                    model: calendarModel
                                    delegate: ThemeBackend.liquidGlass ? calDayGlassDelegate : calDayPlainDelegate
                                }
                            }

                            // Hosted here, not in the cell: the cells clip and this has to float.
                            Rectangle {
                                id: dayTip
                                z: 2
                                readonly property Item cell: (window.hoverDayIndex >= 0 && window.hoverDayIndex < calDayRepeater.count)
                                    ? calDayRepeater.itemAt(window.hoverDayIndex) : null
                                readonly property var names: dayTip.cell ? dayTip.cell.tipNames : undefined

                                // Held through the fade-out: `cell` goes null on exit, which would
                                // otherwise park an empty box at the grid's top-left corner.
                                property var shownNames: undefined
                                property Item shownCell: null
                                onNamesChanged: if (names !== undefined) { shownNames = names; shownCell = cell; }

                                visible: opacity > 0.01
                                opacity: dayTip.names !== undefined ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 150 } }

                                width: dayTipText.implicitWidth + window.s(14)
                                height: dayTipText.implicitHeight + window.s(8)
                                radius: window.s(8)
                                color: ThemeBackend.base
                                border.color: Qt.alpha(window.textAccent, 0.5)
                                border.width: 1

                                // Above the cell, unless that would overrun the weekday names.
                                readonly property real above: dayTip.shownCell ? dayTip.shownCell.y - height - window.s(4) : 0
                                x: dayTip.shownCell ? Math.max(0, Math.min(calGridHost.width - width,
                                                                           dayTip.shownCell.x + (dayTip.shownCell.width - width) / 2)) : 0
                                y: !dayTip.shownCell ? 0 : (above < 0 ? dayTip.shownCell.y + dayTip.shownCell.height + window.s(4) : above)

                                Text {
                                    id: dayTipText
                                    anchors.centerIn: parent
                                    text: dayTip.shownNames !== undefined ? dayTip.shownNames.join("\n") : ""
                                    font.family: ThemeBackend.fontFamily
                                    font.pixelSize: window.s(10)
                                    color: ThemeBackend.text
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                        }
                    }
                }

                Item {
                    id: centralHub
                    Layout.row: 0
                    Layout.column: window.vertical ? 0 : 1
                    Layout.fillWidth: true
                    Layout.fillHeight: !window.vertical
                    Layout.preferredHeight: window.vertical ? window.s(290) : -1

                    opacity: window.introClock
                    scale: 0.85 + (0.15 * window.introClock)
                    transform: Translate { y: window.s(25) * (1.0 - window.introClock) }

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width
                        spacing: window.s(14)

                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Math.min(window.s(340), centralHub.width)
                            Layout.preferredHeight: window.s(190)

                            SunArc {
                                id: sunArc
                                sf: window.sf
                                anchors.fill: parent
                                anchors.topMargin: window.vertical ? window.s(8) : -window.s(16)
                                anchors.leftMargin: window.vertical ? window.s(8) : -window.s(12)
                                anchors.rightMargin: window.vertical ? window.s(8) : -window.s(12)
                                revealed: window.introClock > 0.3
                                opacity: window.hasSun ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 400 } }
                                sunriseMin: window.sunriseMin
                                sunsetMin: window.sunsetMin
                                nowMin: window.currentHour * 60 + window.currentMinute
                                sunriseText: window.todayData ? window.fmtClock(window.todayData.sunrise) : ""
                                sunsetText: window.todayData ? window.fmtClock(window.todayData.sunset) : ""
                                trackColor: Qt.alpha(Festive.decorations ? Festive.gold : window.textAccent, 0.3)
                                progressColor: Festive.decorations ? Festive.gold : window.textAccent
                                labelColor: ThemeBackend.overlay1
                            }

                            Loader {
                                z: 1
                                anchors.fill: sunArc
                                active: Festive.decorations
                                sourceComponent: Component {
                                    Item {
                                        id: sunStar
                                        enabled: false
                                        visible: sunArc.sunUp && sunArc.opacity > 0.01
                                        opacity: sunArc.opacity
                                        property real tw: 0.7

                                        SequentialAnimation on tw {
                                            running: window.visible && sunStar.visible
                                            loops: Animation.Infinite
                                            NumberAnimation { to: 1.0; duration: 1300; easing.type: Easing.InOutSine }
                                            NumberAnimation { to: 0.55; duration: 1300; easing.type: Easing.InOutSine }
                                        }

                                        Item {
                                            x: sunArc.sunX - width / 2
                                            y: sunArc.sunY - height / 2
                                            width: window.s(30)
                                            height: width
                                            scale: 0.88 + 0.16 * sunStar.tw

                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: parent.width
                                                height: width
                                                radius: width / 2
                                                color: Qt.rgba(Festive.gold.r, Festive.gold.g, Festive.gold.b, 0.24)
                                                opacity: sunStar.tw
                                            }
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: parent.width * 0.92
                                                height: Math.max(1.5, window.s(2.4))
                                                radius: height / 2
                                                color: Festive.cream
                                                opacity: 0.8 * sunStar.tw
                                            }
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: Math.max(1.5, window.s(2.4))
                                                height: parent.width * 0.92
                                                radius: width / 2
                                                color: Festive.cream
                                                opacity: 0.8 * sunStar.tw
                                            }
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: window.s(8)
                                                height: width
                                                radius: width / 2
                                                color: Festive.cream
                                            }
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: window.s(24)
                                spacing: 0
                                scale: 0.98 + (0.02 * window.secondPulse)

                                Text {
                                    id: clockTimeText
                                    Layout.alignment: Qt.AlignHCenter
                                    text: DateTime.time
                                    font.family: ThemeBackend.fontFamily
                                    font.weight: Font.Black
                                    font.pixelSize: {
                                        let baseSize = window.s(70);
                                        let len = (DateTime.time || "").length;
                                        if (len <= 5) return baseSize;
                                        let scaleFactor = Math.min(1.0, Math.pow(5 / len, 0.7));
                                        return Math.round(Math.max(window.s(32), baseSize * scaleFactor));
                                    }
                                    color: ThemeBackend.text
                                    style: Text.Outline
                                    styleColor: Qt.alpha(ThemeBackend.crust, 0.4)

                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: window.selectedDate.toLocaleDateString(Qt.locale(I18n.qtLocaleName), DateTime.fullDatePattern)
                                    font.family: ThemeBackend.fontFamily
                                    font.weight: Font.Bold
                                    font.pixelSize: window.s(15)
                                    color: ThemeBackend.subtext0
                                    opacity: 0.9
                                }

                                Text {
                                    Layout.fillWidth: true
                                    readonly property var names: window.selectedInGrid
                                        ? window.holidaysByDay[window.selectedDate.getDate()] : undefined
                                    visible: text !== ""
                                    text: names !== undefined ? names.join("  \u00b7  ") : ""
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    font.family: ThemeBackend.fontFamily
                                    font.pixelSize: window.s(11)
                                    color: window.textAccent
                                    opacity: 0.9
                                }
                            }
                        }

                        Item {
                            id: hourStrip
                            readonly property real pad: window.s(4)
                            readonly property real pillStep: window.s(46) + window.s(6)
                            readonly property int poolSize: Math.min(window.stripSlots.length, window.hourCount + 2)
                            readonly property int poolBase: Math.max(0, Math.min(window.stripSlots.length - poolSize, Math.floor(window.stripPos) - 1))
                            readonly property bool stripSettled: Math.abs(window.stripStart - window.stripPos) < 0.01

                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredHeight: window.s(98)
                            Layout.preferredWidth: window.hourCount * pillStep - window.s(6) + 2 * pad

                            Item {
                                id: hourClip
                                readonly property real edgeRoom: window.s(14)
                                anchors.fill: parent
                                anchors.topMargin: -edgeRoom
                                anchors.bottomMargin: -edgeRoom
                                anchors.leftMargin: -edgeRoom * Math.max(0, Math.min(1, 1 - window.stripPos))
                                anchors.rightMargin: -edgeRoom * Math.max(0, Math.min(1, window.stripPos - (window.stripSlots.length - window.hourCount) + 1))
                                clip: true

                                Item {
                                    id: hourRow
                                    height: window.s(78)
                                    width: Math.max(0, window.stripSlots.length * hourStrip.pillStep - window.s(6))
                                    y: Math.round((hourStrip.height - height) / 2) - hourClip.y
                                    x: hourStrip.pad - window.stripPos * hourStrip.pillStep - hourClip.x

                                    Repeater {
                                        model: hourStrip.poolSize

                                        delegate: Item {
                                            id: hourPill
                                            required property int index
                                            readonly property int slotIndex: hourStrip.poolBase + index
                                            readonly property var slotData: slotIndex >= 0 && slotIndex < window.stripSlots.length ? window.stripSlots[slotIndex] : null
                                            readonly property bool isHighlighted: slotIndex === window.liveHourIndex
                                            readonly property bool glassActive: hourGlassLoader.item !== null && hourGlassLoader.item.active

                                            property real hoverScale: hrMa.containsMouse && !isHighlighted ? 1.04 : 1.0
                                            Behavior on hoverScale { NumberAnimation { duration: 150 } }

                                            x: slotIndex * hourStrip.pillStep
                                            y: 0
                                            width: window.s(46)
                                            height: window.s(78)
                                            z: isHighlighted ? 1 : 0
                                            readonly property real arc: Math.max(-1.3, Math.min(1.3,
                                                (x + width / 2 - (window.stripPos * hourStrip.pillStep + (hourStrip.width / 2 - hourStrip.pad))) / (hourStrip.width / 2)))
                                            readonly property real emphasis: Math.max(0, 1 - Math.abs(slotIndex - window.liveHourIndex) / 5)
                                            scale: (isHighlighted ? 1.08 + 0.12 * window.focusStrength : 1.0 - (1.0 - (0.84 + 0.14 * emphasis)) * window.focusStrength) * hoverScale
                                            opacity: isHighlighted ? 1.0 : 0.85 - (0.85 - (0.35 + 0.5 * emphasis)) * window.focusStrength
                                            rotation: -arc * 9 + window.stripSpin
                                            transform: Translate { y: (0.5 - hourPill.arc * hourPill.arc) * window.s(14) }

                                            Rectangle {
                                                id: hourPillRect
                                                anchors.fill: parent
                                                radius: Math.min(window.s(16), ThemeBackend.borderRadius * 1.25)
                                                color: hourPill.glassActive ? "transparent" : (hourPill.isHighlighted ? (Festive.decorations ? Festive.green : window.textAccent) : (hrMa.containsMouse ? Qt.lighter(ThemeBackend.surface0, 1.12) : ThemeBackend.surface0))
                                                Behavior on color { enabled: hourStrip.stripSettled; ColorAnimation { duration: 150 } }

                                                Loader {
                                                    id: hourGlassLoader
                                                    anchors.fill: parent
                                                    active: ThemeBackend.liquidGlass
                                                    sourceComponent: Component {
                                                        GlassFill {
                                                            anchors.fill: parent
                                                            radius: hourPillRect.radius
                                                            forceClear: true
                                                            tintColor: hourPill.isHighlighted ? (Festive.decorations ? Festive.green : window.textAccent) : ThemeBackend.surface0
                                                            tintAmount: hourPill.isHighlighted ? 0.4 : 0.2
                                                            tintStrength: 1.0
                                                            press: hrMa.pressed ? 0.8 : (hrMa.containsMouse ? 0.25 : 0)
                                                            Behavior on press { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                                                        }
                                                    }
                                                }

                                                ColumnLayout {
                                                    anchors.centerIn: parent
                                                    spacing: window.s(3)

                                                    Text {
                                                        Layout.alignment: Qt.AlignHCenter
                                                        text: hourPill.slotData ? hourPill.slotData.time : ""
                                                        font.family: ThemeBackend.fontFamily
                                                        font.weight: Font.Bold
                                                        font.pixelSize: window.s(10.5)
                                                        color: (hourPill.isHighlighted && !hourPill.glassActive) ? (Festive.decorations ? Festive.cream : ThemeBackend.base) : (hrMa.containsMouse || hourPill.isHighlighted ? ThemeBackend.text : ThemeBackend.overlay1)
                                                        Behavior on color { enabled: hourStrip.stripSettled; ColorAnimation { duration: 150 } }
                                                    }

                                                    Text {
                                                        Layout.alignment: Qt.AlignHCenter
                                                        text: hourPill.slotData ? (hourPill.slotData.icon || (window.dayData ? window.dayData.icon : "")) : ""
                                                        font.family: ThemeBackend.fontFamily
                                                        font.pixelSize: window.s(16)
                                                        color: (hourPill.isHighlighted && !hourPill.glassActive) ? (Festive.decorations ? Festive.cream : ThemeBackend.base) : (hourPill.slotData ? window.toneColor(hourPill.slotData.tone) : ThemeBackend.text)
                                                    }

                                                    Text {
                                                        Layout.alignment: Qt.AlignHCenter
                                                        text: hourPill.slotData ? (hourPill.slotData.temp + "°") : ""
                                                        font.family: ThemeBackend.fontFamily
                                                        font.weight: Font.Black
                                                        font.pixelSize: window.s(12)
                                                        color: (hourPill.isHighlighted && !hourPill.glassActive) ? (Festive.decorations ? Festive.cream : ThemeBackend.base) : ThemeBackend.text
                                                    }
                                                }

                                            }

                                            MouseArea { id: hrMa; anchors.fill: parent; hoverEnabled: true }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Item {
                    id: weatherContainer
                    Layout.row: window.vertical ? 1 : 0
                    Layout.column: window.vertical ? 0 : 2
                    Layout.fillWidth: window.vertical
                    Layout.fillHeight: true
                    Layout.preferredWidth: window.s(260)
                    Layout.preferredHeight: window.vertical ? window.s(330) : -1

                    opacity: window.introWeather
                    transform: Translate { x: window.s(40) * (1.0 - window.introWeather) }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: window.s(10)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: window.s(10)
                            layoutDirection: I18n.layoutDirection

                            IconButton {
                                Layout.preferredWidth: window.s(28)
                                Layout.preferredHeight: window.s(28)
                                size: window.s(28)
                                cornerRadius: window.s(8)
                                buttonIcon: I18n.rtl ? "" : ""
                                iconFontSize: window.s(12)
                                accentColor: ThemeBackend.surface0
                                textColor: isHoveredOrHighlighted ? window.textAccent : ThemeBackend.overlay1
                                onClicked: window.setWeatherView(window.targetWeatherView - 1)
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: window.dayData && window.dayData.day_full ? window.dayData.day_full.toUpperCase() : I18n.t("calendar.loading")
                                font.family: ThemeBackend.fontFamily
                                font.weight: Font.Black
                                font.pixelSize: window.s(14)
                                fontSizeMode: Text.Fit
                                minimumPixelSize: window.s(8)
                                color: ThemeBackend.text
                            }

                            IconButton {
                                Layout.preferredWidth: window.s(28)
                                Layout.preferredHeight: window.s(28)
                                size: window.s(28)
                                cornerRadius: window.s(8)
                                buttonIcon: I18n.rtl ? "" : ""
                                iconFontSize: window.s(12)
                                accentColor: ThemeBackend.surface0
                                textColor: isHoveredOrHighlighted ? window.textAccent : ThemeBackend.overlay1
                                onClicked: window.setWeatherView(window.targetWeatherView + 1)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Text {
                                Layout.alignment: window.vertical ? Qt.AlignHCenter : Qt.AlignRight
                                text: (window.offline ? "--" : window.displayedTemp.toFixed(1)) + (WeatherBridge.unitSym || "°")
                                font.family: ThemeBackend.fontFamily
                                font.weight: Font.Black
                                font.pixelSize: window.s(58)
                                color: window.tempGlowColor
                                style: Text.Outline
                                styleColor: window.isTempAnimating ? Qt.alpha(window.tempGlowColor, 0.5) : Qt.alpha(ThemeBackend.crust, 0.4)

                                Behavior on color { ColorAnimation { duration: 250 } }
                                Behavior on styleColor { ColorAnimation { duration: 250 } }
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: window.vertical ? Text.AlignHCenter : Text.AlignRight
                                text: window.cityName
                                font.family: ThemeBackend.fontFamily
                                font.weight: Font.Bold
                                font.pixelSize: window.s(14)
                                color: ThemeBackend.text
                                elide: Text.ElideRight
                                visible: text !== ""
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.topMargin: window.s(2)
                                horizontalAlignment: window.vertical ? Text.AlignHCenter : Text.AlignRight
                                text: window.dayData ? window.dayData.desc : ""
                                font.family: ThemeBackend.fontFamily
                                font.weight: Font.Medium
                                font.pixelSize: window.s(13)
                                elide: Text.ElideRight
                                color: window.textAccent
                                Behavior on color { ColorAnimation { duration: 1000 } }
                                opacity: window.dayOpacity
                            }
                        }

                        Item { Layout.fillHeight: true }

                        Item {
                            id: dayStrip
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(70)

                            Rectangle {
                                id: dayHighlight
                                readonly property Item currentItem: dayRepeater.count > 0 ? dayRepeater.itemAt(Math.min(window.targetWeatherView, dayRepeater.count - 1)) : null
                                property real targetLeft: currentItem ? currentItem.x : 0
                                property real targetRight: currentItem ? currentItem.x + currentItem.width : 0
                                property real actualLeft: targetLeft
                                property real actualRight: targetRight
                                property int prevIdx: window.targetWeatherView
                                property int curIdx: window.targetWeatherView

                                onCurIdxChanged: {
                                    if (curIdx > prevIdx) { dayRightAnim.duration = 200; dayLeftAnim.duration = 350; }
                                    else if (curIdx < prevIdx) { dayLeftAnim.duration = 200; dayRightAnim.duration = 350; }
                                    prevIdx = curIdx;
                                }

                                Behavior on actualLeft { NumberAnimation { id: dayLeftAnim; duration: 250; easing.type: Easing.OutExpo } }
                                Behavior on actualRight { NumberAnimation { id: dayRightAnim; duration: 250; easing.type: Easing.OutExpo } }

                                readonly property bool isMoving: Math.abs(actualLeft - targetLeft) > 0.5 || Math.abs(actualRight - targetRight) > 0.5
                                property real lift: (dayHighlightGlass.active && isMoving) ? 1.0 : 0.0
                                Behavior on lift { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }

                                x: actualLeft
                                width: Math.max(0, actualRight - actualLeft)
                                height: parent.height
                                radius: window.s(9)
                                scale: 1.0 + 0.1 * lift
                                transformOrigin: Item.Center
                                visible: dayRepeater.count > 0
                                color: dayHighlightGlass.active ? "transparent" : Qt.alpha(Festive.decorations ? Festive.red : window.textAccent, 0.2)
                                Behavior on color { ColorAnimation { duration: 150 } }

                                GlassFill {
                                    id: dayHighlightGlass
                                    anchors.fill: parent
                                    radius: parent.radius
                                    tintColor: Festive.decorations ? Festive.red : window.textAccent
                                    tintAmount: 0.4
                                    shadow: 1
                                    press: 0.35 + 0.65 * dayHighlight.lift
                                }

                            }

                            RowLayout {
                                anchors.fill: parent
                                spacing: window.s(4)
                                layoutDirection: I18n.layoutDirection

                                Repeater {
                                    id: dayRepeater
                                    model: window.stripDays

                                    Rectangle {
                                        id: dayCell
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.preferredWidth: 1

                                        readonly property bool selected: index === window.targetWeatherView
                                        readonly property bool glassActive: dayCellGlassLoader.item !== null && dayCellGlassLoader.item.active
                                        readonly property real dMin: Number(modelData.min)
                                        readonly property real dMax: Number(modelData.max)
                                        readonly property bool hasRange: !window.offline && !isNaN(dMin) && !isNaN(dMax) && isFinite(window.rangeMin) && isFinite(window.rangeMax)
                                        readonly property real span: Math.max(0.0001, window.rangeMax - window.rangeMin)

                                        radius: window.s(9)
                                        color: (selected || glassActive) ? "transparent" : (dayMa.containsMouse ? Qt.alpha(ThemeBackend.surface0, 0.6) : "transparent")
                                        Behavior on color { ColorAnimation { duration: 150 } }

                                        Loader {
                                            id: dayCellGlassLoader
                                            anchors.fill: parent
                                            active: ThemeBackend.liquidGlass && dayMa.containsMouse && !dayCell.selected
                                            sourceComponent: Component {
                                                GlassFill {
                                                    anchors.fill: parent
                                                    radius: dayCell.radius
                                                    forceClear: true
                                                    tintColor: ThemeBackend.surface0
                                                    tintAmount: 0.2
                                                    tintStrength: 1.0
                                                    press: dayMa.pressed ? 0.8 : 0.25
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: window.s(4)
                                            spacing: window.s(2)

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.day || ""
                                                font.family: ThemeBackend.fontFamily
                                                font.weight: Font.Black
                                                font.pixelSize: window.s(10.5)
                                                color: dayCell.selected ? ThemeBackend.text : ThemeBackend.overlay1
                                                horizontalAlignment: Text.AlignHCenter
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.icon || ""
                                                font.family: ThemeBackend.fontFamily
                                                font.pixelSize: window.s(15)
                                                color: window.toneColor(modelData.tone)
                                                horizontalAlignment: Text.AlignHCenter
                                            }

                                            Item {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: window.s(4)
                                                Layout.leftMargin: window.s(4)
                                                Layout.rightMargin: window.s(4)

                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: height / 2
                                                    color: Qt.alpha(ThemeBackend.overlay0, 0.3)
                                                }

                                                Rectangle {
                                                    visible: dayCell.hasRange
                                                    height: parent.height
                                                    radius: height / 2
                                                    x: (dayCell.dMin - window.rangeMin) / dayCell.span * (parent.width - width)
                                                    width: Math.max(parent.height, (dayCell.dMax - dayCell.dMin) / dayCell.span * parent.width)
                                                    color: modelData.tone ? window.toneColor(modelData.tone) : window.textAccent
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: dayCell.hasRange ? Math.round(dayCell.dMax) + "°" : "--"
                                                font.family: ThemeBackend.fontFamily
                                                font.weight: Font.Bold
                                                font.pixelSize: window.s(10.5)
                                                color: ThemeBackend.text
                                                horizontalAlignment: Text.AlignHCenter
                                            }
                                        }

                                        MouseArea {
                                            id: dayMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: window.setWeatherView(index)
                                        }
                                    }
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: window.s(8)
                            columnSpacing: window.s(8)
                            layoutDirection: I18n.layoutDirection

                            Repeater {
                                model: 4

                                ClickButton {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.preferredHeight: window.s(40)
                                    cornerRadius: window.s(9)
                                    horizontalPadding: window.s(8)

                                    buttonIcon: index === 0 ? "" : index === 1 ? "" : index === 2 ? "" : ""
                                    buttonText: window.offline ? "--" : window.targetDayData ? (
                                        index === 0 ? window.targetDayData.wind + " " + (WeatherBridge.unit === "imperial" ? I18n.t("widgets.weather.mph", "mph") : I18n.t("widgets.weather.kmh", "km/h")) :
                                        index === 1 ? window.targetDayData.humidity + "%" :
                                        index === 2 ? window.targetDayData.pop + "%" :
                                        window.targetDayData.feels_like + "°"
                                    ) : ""
                                    subText: index === 0 ? I18n.t("calendar.weather.wind") : index === 1 ? I18n.t("calendar.weather.humid") : index === 2 ? I18n.t("calendar.weather.rain") : I18n.t("calendar.weather.feels")

                                    iconFontSize: window.s(14)
                                    textFontSize: window.s(11.5)

                                    accentColor: ThemeBackend.surface0
                                    textColor: isHoveredOrHighlighted ? window.textAccent : ThemeBackend.subtext0
                                }
                            }
                        }
                    }
                }
            }

        }
    }
}
