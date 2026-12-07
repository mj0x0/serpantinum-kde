import "../../services/dock"
import "../../services/layout"
import "../../services/reusables"
import "../../services/theme"
import "../../services/timer"
import QtQuick
import QtQml
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Variants {
    model: Quickshell.screens

    delegate: Component {
        PanelWindow {
            id: floatingWidget
            required property var modelData
            screen: modelData

            WlrLayershell.namespace: "qs-floating-overlay"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            // Blur geometry computed by hand, not via Region { item }: the sidebar is ROTATED
            // per edge and an item-bound region ignores the transform, stranding the blur.
            readonly property rect panelBlurRect: {
                // Touch every animated input so this re-evaluates during the slide,
                // morph and expand animations (QML can't see through mapToItem).
                var _deps = sidebarContainer.x + sidebarContainer.y
                          + sidebarContainer.rotation
                          + morphOrigin.width + morphOrigin.height
                          + floatingWidget.currentExtraWidth
                          + floatingWidget.currentExtraLength;
                if (!morphingBackground || morphingBackground.width <= 0)
                    return Qt.rect(0, 0, 0, 0);

                // A Region carries one radius, so push its attached-side corners off screen.
                var edgeR = floatingWidget.containerRadius;
                var r = morphingBackground.mapToItem(null, -edgeR, 0,
                                                     morphingBackground.width + edgeR,
                                                     morphingBackground.height);
                if (!r || r.width <= 0 || r.height <= 0)
                    return Qt.rect(0, 0, 0, 0);

                // Collapse the region once the panel clears the viewport, or the blur is left behind.
                if (r.x + r.width <= 0 || r.y + r.height <= 0
                    || r.x >= floatingWidget.width || r.y >= floatingWidget.height)
                    return Qt.rect(0, 0, 0, 0);
                return r;
            }

            // Quickshell's parser rejects an inline Region {} as a ternary operand; use an id.
            BackgroundEffect.blurRegion: Blur.enabled ? floatingBlurRegion : null
            Region {
                id: floatingBlurRegion
                x: Math.round(floatingWidget.panelBlurRect.x)
                y: Math.round(floatingWidget.panelBlurRect.y)
                width: Math.round(floatingWidget.panelBlurRect.width)
                height: Math.round(floatingWidget.panelBlurRect.height)
                radius: floatingWidget.containerRadius
            }

            // Hide the overlay over fullscreen apps; state from the KWin bridge.
            visible: !floatingWidget.fullscreenActive && !floatingWidget.refocusBlip

            // Explicit grab, not `focusable:` — KWin won't refocus the old window after OnDemand
            WlrLayershell.keyboardFocus: (isExpanded && (!isPinned || (typeof mainHoverTracker !== "undefined" && mainHoverTracker.hovered)))
                ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            // --- FULL SCREEN LAYOUT & TOPBAR CLEARANCE ---
            anchors {
                top: false; bottom: true; left: true; right: true
            }
            implicitHeight: floatingWidget.screen.height - 60

            // --- FOCUS TRACKING (FALLBACK CLOSER) ---
            Item {
                id: focusTracker
                focus: true
                // Focus may be on its way to a tab's text field; decide once it has settled.
                onActiveFocusChanged: {
                    if (!activeFocus && !floatingWidget.isPinned)
                        Qt.callLater(floatingWidget.collapseOnFocusLoss);
                }
            }

            function collapseOnFocusLoss() {
                if (isPinned || hasInputFocus || focusTracker.activeFocus) return;
                isExpanded = false;
                hideTimer.restart();
            }

            // KWin only refocuses the app when the layer surface unmaps, not when a
            // mapped surface drops keyboard interactivity — so blip once fully hidden.
            property bool refocusBlip: false
            onVisibleProgressChanged: {
                if (visibleProgress <= 0 && !isSidebarVisible && !edgeTransitionTimer.running)
                    refocusBlip = true;
            }
            onRefocusBlipChanged: if (refocusBlip) refocusBlipTimer.restart()
            Timer {
                id: refocusBlipTimer
                interval: 50
                onTriggered: floatingWidget.refocusBlip = false
            }

            // --- HIDE-ON-FULLSCREEN --------------------------------------------
            property bool fullscreenActive: false
            readonly property string fsPath: (Quickshell.env("XDG_RUNTIME_DIR") !== "" ? Quickshell.env("XDG_RUNTIME_DIR") : "/tmp") + "/quickshell/fullscreen"
            onFullscreenActiveChanged: {
                if (fullscreenActive) {   // collapse so nothing lingers when it returns
                    floatingWidget.isExpanded = false;
                    floatingWidget.isSidebarVisible = false;
                    floatingWidget.ipcGrace = false;
                    floatingWidget.isPeekVisible = false;
                }
            }
            Process {
                id: fsReader
                running: true
                command: ["bash", "-c", "cat '" + floatingWidget.fsPath + "' 2>/dev/null || echo 0"]
                stdout: StdioCollector { onStreamFinished: { floatingWidget.fullscreenActive = (this.text.trim() === "1"); } }
            }
            Process {
                id: fsWatcher
                running: true
                command: ["bash", "-c", "F='" + floatingWidget.fsPath + "'; while [ ! -f \"$F\" ]; do sleep 1; done; setpriv --pdeathsig KILL inotifywait -qq -e close_write,modify \"$F\" 2>/dev/null || sleep 2"]
                onExited: { fsReader.running = false; fsReader.running = true; fsWatcher.running = false; fsWatcher.running = true; }
            }

            // --- STATE LOGIC ---
            property bool isPinned: false 
            property bool useGraceTimer: false // Tracks if the 3s drag grace period is active
            // Opened by keybind rather than by pointer: nothing is hovering it, so the
            // normal 800ms auto-hide would close it before it could be used.
            property bool ipcGrace: false
            property int ipcGraceMs: 10000
            
            onIsPinnedChanged: {
                if (!isPinned) kickTimer();
            }

            property int hoveredBars: 0

            // --- MODULE CONFIGURATION ---
            property var tabModules: [
                "quickactions/ColorPicker.qml",
		"quickactions/SystemUsage.qml",
		"quickactions/Timer.qml",
		"quickactions/Notes.qml"
            ]

            property int tabCount: Math.max(1, tabModules.length)

            function tabInfo(index) {
                const mod = (index >= 0 && index < floatingWidget.tabModules.length) ? floatingWidget.tabModules[index] : "";
                if (mod.indexOf("ColorPicker") !== -1) return { name: "Colour", icon: "󰈊" };
                if (mod.indexOf("SystemUsage") !== -1) return { name: "System", icon: "󰍛" };
                if (mod.indexOf("Timer") !== -1) return { name: TimerState.modeName, icon: TimerState.modeIcon };
                if (mod.indexOf("Notes") !== -1) return { name: "Notes", icon: "󰈙" };
                return { name: "Tab", icon: "󰍜" };
            }

            // The active pill grows to its label, so the rail needs the text width up front.
            TextMetrics {
                id: activeTabMetrics
                font.family: Fonts.ui
                font.pixelSize: floatingWidget.s(10)
                font.weight: Font.Bold
                text: floatingWidget.tabInfo(floatingWidget.activeIndex).name
            }

            // --- IPC CONTROLS ---
            IpcHandler {
                target: "floating"

                function setIndex(idx: string) {
                    let newIdx = parseInt(idx);
                    if (!isNaN(newIdx) && newIdx >= 0 && newIdx < floatingWidget.tabCount) {
                        floatingWidget.activeIndex = newIdx;
                    }
                }

                function forceReload() {
                    Quickshell.reload(true) 
                }

                // Same entry point as the edge-peek, so the panel arrives in a normal state.
                function show() {
                    var pos = floatingWidget.currentPos > 0 ? floatingWidget.currentPos
                                                            : floatingWidget.height / 2;
                    floatingWidget.ipcGrace = true;
                    floatingWidget.showSidebar(floatingWidget.activeEdge, pos);
                    floatingWidget.isExpanded = true;
                    floatingWidget.kickTimer();
                }

                function hide() {
                    floatingWidget.ipcGrace = false;
                    floatingWidget.isExpanded = false;
                    floatingWidget.isSidebarVisible = false;
                }

                function toggle() {
                    if (floatingWidget.isSidebarVisible)
                        hide();
                    else
                        show();
                }

                // Open straight onto a tab: `ipc call floating openTab 2`.
                function openTab(idx: string) {
                    setIndex(idx);
                    show();
                }
            }

            // --- UNIVERSAL SHORTCUT ROUTER ---
            // A tab with a focused text field keeps the keys and holds the panel open.
            readonly property bool hasInputFocus: {
                let loader = (typeof moduleRepeater !== "undefined" && activeIndex >= 0 && activeIndex < moduleRepeater.count)
                    ? moduleRepeater.itemAt(activeIndex)
                    : null;
                let mod = (loader && loader.status === Loader.Ready && loader.item) ? loader.item : null;
                if (mod && mod.hasInputFocus !== undefined) {
                    return Boolean(mod.hasInputFocus);
                }
                return false;
            }

            onHasInputFocusChanged: {
                if (hasInputFocus) {
                    hideTimer.stop();
                    useGraceTimer = false;
                }
            }

            function unfocusAllInputs() {
                if (typeof moduleRepeater !== "undefined") {
                    for (let i = 0; i < moduleRepeater.count; i++) {
                        let ldr = moduleRepeater.itemAt(i);
                        if (ldr && ldr.item && typeof ldr.item.unfocusInputs === "function") {
                            ldr.item.unfocusInputs();
                        }
                    }
                }
                if (isExpanded) {
                    focusTracker.forceActiveFocus();
                }
            }

            function childIntercepts(sequenceStr) {
                // If not expanded, parent always keeps control
                if (!isExpanded) return false; 

                if (typeof moduleRepeater !== "undefined" && activeIndex >= 0 && activeIndex < moduleRepeater.count) {
                    let loader = moduleRepeater.itemAt(activeIndex);
                    
                    if (loader && loader.status === Loader.Ready && loader.item) {
                        // Check if the child has exposed a list of shortcuts it wants to steal
                        if (loader.item.interceptedShortcuts !== undefined) {
                            return loader.item.interceptedShortcuts.includes(sequenceStr);
                        }
                    }
                }
                return false; // Safe default: parent retains the shortcut
            }

            // --- KEYBOARD SHORTCUTS & ACTIVITY TRACKER ---
            function kickTimer() {
                if (!isPinned && !floatingWidget.hasInputFocus) {
                    if ((typeof mainHoverTracker !== "undefined" && mainHoverTracker.hovered) ||
                        (typeof sidebarDragArea !== "undefined" && (sidebarDragArea.containsMouse || sidebarDragArea.pressed)) ||
                        (typeof gridMouseArea !== "undefined" && (gridMouseArea.containsMouse || gridMouseArea.pressed)) ||
                        (typeof peekMouse !== "undefined" && (peekMouse.containsMouse || peekMouse.pressed)) ||
                        (typeof pinMouse !== "undefined" && pinMouse.containsMouse) ||
                        (typeof expandMouse !== "undefined" && expandMouse.containsMouse) ||
                        floatingWidget.hoveredBars > 0) {
                        return;
                    }
                    hideTimer.restart();
                }
            }

            Shortcut { enabled: floatingWidget.isSidebarVisible && !floatingWidget.hasInputFocus && !floatingWidget.childIntercepts("Tab"); sequence: "Tab"; onActivated: { floatingWidget.activeIndex = (floatingWidget.activeIndex + 1) % floatingWidget.tabCount; floatingWidget.kickTimer(); } }
            Shortcut { enabled: floatingWidget.isSidebarVisible && !floatingWidget.hasInputFocus && !floatingWidget.childIntercepts("Shift+Tab"); sequence: "Shift+Tab"; onActivated: { floatingWidget.activeIndex = (floatingWidget.activeIndex + (floatingWidget.tabCount - 1)) % floatingWidget.tabCount; floatingWidget.kickTimer(); } }
            Shortcut { enabled: floatingWidget.isSidebarVisible && !floatingWidget.childIntercepts("Return"); sequence: "Return"; onActivated: { floatingWidget.isExpanded = !floatingWidget.isExpanded; floatingWidget.kickTimer(); } }
            Shortcut { enabled: floatingWidget.isSidebarVisible && !floatingWidget.childIntercepts("Enter"); sequence: "Enter"; onActivated: { floatingWidget.isExpanded = !floatingWidget.isExpanded; floatingWidget.kickTimer(); } }
            // kickTimer so unpinning by keyboard restarts auto-hide, as leaving the pin button does.
            Shortcut { enabled: floatingWidget.isSidebarVisible && !floatingWidget.childIntercepts("Ctrl+Shift+P"); sequence: "Ctrl+Shift+P"; onActivated: { floatingWidget.isPinned = !floatingWidget.isPinned; floatingWidget.kickTimer(); } }

            // Instantiator, not Repeater: a Repeater silently drops non-Item delegates, and
            // Shortcut is a plain QtObject - which is why the digits did nothing.
            Instantiator {
                model: floatingWidget.tabCount
                delegate: Shortcut {
                    required property int index
                    enabled: floatingWidget.isSidebarVisible && !floatingWidget.hasInputFocus && !floatingWidget.childIntercepts("" + (index + 1))
                    sequence: "" + (index + 1)
                    onActivated: {
                        floatingWidget.activeIndex = index;
                        floatingWidget.isExpanded = true;
                        floatingWidget.kickTimer();
                    }
                }
            }
            
            Shortcut { 
                enabled: floatingWidget.isSidebarVisible && floatingWidget.activeEdge === "bottom" && !floatingWidget.childIntercepts("Left")
                sequence: "Left"
                onActivated: { floatingWidget.activeIndex = Math.max(0, floatingWidget.activeIndex - 1); floatingWidget.kickTimer(); } 
            }
            Shortcut { 
                enabled: floatingWidget.isSidebarVisible && floatingWidget.activeEdge === "bottom" && !floatingWidget.childIntercepts("Right")
                sequence: "Right"
                onActivated: { floatingWidget.activeIndex = Math.min(floatingWidget.tabCount - 1, floatingWidget.activeIndex + 1); floatingWidget.kickTimer(); } 
            }
            Shortcut { 
                enabled: floatingWidget.isSidebarVisible && (floatingWidget.activeEdge === "left" || floatingWidget.activeEdge === "right") && !floatingWidget.childIntercepts("Up")
                sequence: "Up"
                onActivated: { 
                    let step = floatingWidget.activeEdge === "right" ? 1 : -1;
                    floatingWidget.activeIndex = Math.max(0, Math.min(floatingWidget.tabCount - 1, floatingWidget.activeIndex + step)); 
                    floatingWidget.kickTimer(); 
                } 
            }
            Shortcut { 
                enabled: floatingWidget.isSidebarVisible && (floatingWidget.activeEdge === "left" || floatingWidget.activeEdge === "right") && !floatingWidget.childIntercepts("Down")
                sequence: "Down"
                onActivated: { 
                    let step = floatingWidget.activeEdge === "right" ? -1 : 1;
                    floatingWidget.activeIndex = Math.max(0, Math.min(floatingWidget.tabCount - 1, floatingWidget.activeIndex + step)); 
                    floatingWidget.kickTimer(); 
                } 
            }

            Shortcut { 
                enabled: floatingWidget.isSidebarVisible && !floatingWidget.childIntercepts("Escape")
                sequence: "Escape"
                onActivated: {
                    if (floatingWidget.isExpanded) {
                        floatingWidget.isExpanded = false;
                        floatingWidget.kickTimer();
                    } else if (!floatingWidget.isPinned) {
                        floatingWidget.isSidebarVisible = false;
                        floatingWidget.isPeekVisible = true;
                        peekHideTimer.restart();
                    }
                }
            }

            // --- SCALER & THEMING ---
            Scaler {
                id: scaler
                currentWidth: floatingWidget.screen.width
                currentHeight: floatingWidget.screen.height
            }

            property real baseScale: scaler.baseScale
            function s(val) { 
                let res = scaler.s(val); 
                return isNaN(res) ? val : res; 
            }

            MatugenColors { id: mocha }

            // --- DYNAMIC LAYOUT LOGIC ---
            property int activeIndex: 0
            onActiveIndexChanged: unfocusAllInputs()
            property bool isExpanded: false

            property var currentLayoutTemplate: [{x: 0, y: 0, w: 1, h: 1}]

            function evaluateDrag(gpStartX, gpStartY, gpMouseX, gpMouseY) {
                let delta = 0;
                if (activeEdge === "left") delta = gpMouseX - gpStartX;
                else if (activeEdge === "right") delta = gpStartX - gpMouseX;
                else if (activeEdge === "bottom") delta = gpStartY - gpMouseY;

                if (delta > s(30) && !isExpanded) {
                    isExpanded = true;
                } else if (delta < -s(30) && (isExpanded || isSidebarVisible)) {
                    isExpanded = false;
                    if (!isPinned) {
                        isSidebarVisible = false;
                        isPeekVisible = true;
                        peekHideTimer.restart(); 
                    }
                }
            }
            
            property real containerRadius: Radius.outer(s(15))
            property real outerCornerRadius: Radius.scaled(s(24), 1.5, s(24))
            property real edgeBleed: Math.max(2, Math.ceil(s(2)))

            property real h_in: s(32) 
            property real h_ac: Math.max(Math.round(s(54)), Math.round(activeTabMetrics.width + s(20)))
            property real itemSpacing: s(10)

            property real buttonSize: s(19)
            property real controlAreaHeight: buttonSize * 2 + s(14)

            property real barOffsetY: activeEdge === "left" ? (controlAreaHeight + itemSpacing) : 0

            function getTargetY(idx, activeIdx) {
                let y = 0;
                for (let i = 0; i < idx; i++) {
                    y += (i === activeIdx ? h_ac : h_in) + itemSpacing;
                }
                return y;
            }

            // --- SYNCHRONIZED MORPH PROGRESS ---
            property real baseExpandedWidth: s(378)
            property real baseExpandedExtraLength: s(224)
            property real expandedPadding: s(15)
            
            property real targetExpandedExtraLength: baseExpandedExtraLength

            property real expandedWidth: baseExpandedWidth
            property real expandedExtraLength: baseExpandedExtraLength

            Behavior on expandedWidth { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 450; easing.type: Easing.OutQuart } }
            Behavior on expandedExtraLength { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 450; easing.type: Easing.OutQuart } }

            property real expandProgress: isExpanded ? 1.0 : 0.0
            Behavior on expandProgress { 
                enabled: !floatingWidget.disableAnim
                NumberAnimation { duration: 450; easing.type: Easing.OutQuart } 
            }

            property real visibleProgress: isSidebarVisible ? 1.0 : 0.0
            Behavior on visibleProgress { 
                enabled: !floatingWidget.disableAnim
                NumberAnimation { duration: 300; easing.type: Easing.OutExpo } 
            }

            property real currentExtraWidth: (expandedWidth + expandedPadding) * expandProgress
            property real currentExtraLength: expandedExtraLength * expandProgress
            
            property real totalSidebarWidth: s(35) + currentExtraWidth

            // --- PRECISE MATHEMATICAL WAYLAND INPUT MASK ---
	    property var activeMaskAABB: {
		if (!floatingWidget.isSidebarVisible) return Qt.rect(0, 0, 0, 0);
                let cw = sidebarContainer.width;
                let ch = sidebarContainer.height;
                let cx = sidebarContainer.x + cw / 2;
                let cy = sidebarContainer.y + ch / 2;

                let innerW = floatingWidget.sidebarW + floatingWidget.currentExtraWidth;
                let innerH = floatingWidget.baseSidebarH + floatingWidget.currentExtraLength;

                let buffer = floatingWidget.s(15); 

                let relMinX = -cw / 2 - buffer;
                let relMaxX = -cw / 2 + innerW + buffer;
                let relMinY = -innerH / 2 - floatingWidget.outerCornerRadius - buffer;
                let relMaxY = innerH / 2 + floatingWidget.outerCornerRadius + buffer;

                let rot = floatingWidget.targetRotation;
                let aabbX = 0, aabbY = 0, aabbW = 0, aabbH = 0;
                
                if (rot === 0) {
                    aabbX = cx + relMinX;
                    aabbY = cy + relMinY;
                    aabbW = relMaxX - relMinX;
                    aabbH = relMaxY - relMinY;
                } else if (rot === 180) {
                    aabbX = cx - relMaxX;
                    aabbY = cy - relMaxY;
                    aabbW = relMaxX - relMinX;
                    aabbH = relMaxY - relMinY;
                } else if (rot === -90) {
                    aabbX = cx + relMinY;
                    aabbY = cy - relMaxX;
                    aabbW = relMaxY - relMinY; 
                    aabbH = relMaxX - relMinX;
                } else {
                    aabbW = innerW + buffer * 2; 
                    aabbH = innerH + floatingWidget.outerCornerRadius * 2 + buffer * 2;
                    aabbX = cx - aabbW / 2; 
                    aabbY = cy - aabbH / 2;
                }
                
                return Qt.rect(aabbX, aabbY, aabbW, aabbH);
            }

            // --- DOCK GAP ---
            // The dock reveals from its own strip under ours (Overlay beats Top), so its span
            // of the shared edge is left alone. Hidden or not, its window keeps that span.
            readonly property bool dockHere: DockState.active && DockState.position !== "top"
                && DockState.screen !== null && DockState.screen.name === floatingWidget.screen.name
            // This window starts below the bar's clearance, so a screen y shifts by that much.
            readonly property real dockGapStart: !dockHere ? 0
                : DockState.position === "bottom"
                    ? DockState.start - floatingWidget.screen.x
                    : DockState.start - floatingWidget.screen.y - (floatingWidget.screen.height - floatingWidget.height)
            readonly property real dockGapEnd: dockGapStart + DockState.length
            // An edge strip runs 0..stripEnd, then resumes at stripResume (both = size: no gap).
            function stripEnd(edge) {
                let size = edge === "bottom" ? width : height;
                return (dockHere && DockState.position === edge) ? Math.max(0, Math.min(size, dockGapStart)) : size;
            }
            function stripResume(edge) {
                let size = edge === "bottom" ? width : height;
                return (dockHere && DockState.position === edge) ? Math.max(0, Math.min(size, dockGapEnd)) : size;
            }
            readonly property bool edgeHovered: leftEdge.containsMouse || leftEdgeB.containsMouse
                || rightEdge.containsMouse || rightEdgeB.containsMouse
                || bottomEdge.containsMouse || bottomEdgeB.containsMouse

            function edgeEntered(edge, pos) {
                peekHideTimer.stop();
                if (isSidebarVisible || pendingMode === "sidebar") {
                    showSidebar(edge, pos);
                } else if (isPeekVisible) {
                    showPeek(edge, pos);
                } else {
                    peekShowTimer.pendingShowEdge = edge;
                    peekShowTimer.pendingShowPos = pos;
                    peekShowTimer.restart();
                }
            }
            function edgeMoved(edge, pos) {
                if (isSidebarVisible || pendingMode === "sidebar") showSidebar(edge, pos);
                else if (isPeekVisible) showPeek(edge, pos);
                else peekShowTimer.pendingShowPos = pos;
            }
            function edgeExited() {
                peekShowTimer.stop();
                peekHideTimer.restart();
            }

            mask: Region {
                Region { x: 0; y: 0; width: 1; height: floatingWidget.stripEnd("left") }
                Region { x: 0; y: floatingWidget.stripResume("left"); width: 1; height: floatingWidget.height - floatingWidget.stripResume("left") }
                Region { x: floatingWidget.width - 1; y: 0; width: 1; height: floatingWidget.stripEnd("right") }
                Region { x: floatingWidget.width - 1; y: floatingWidget.stripResume("right"); width: 1; height: floatingWidget.height - floatingWidget.stripResume("right") }
                Region { x: 0; y: floatingWidget.height - 1; width: floatingWidget.stripEnd("bottom"); height: 1 }
                Region { x: floatingWidget.stripResume("bottom"); y: floatingWidget.height - 1; width: floatingWidget.width - floatingWidget.stripResume("bottom"); height: 1 }

                Region {
                    x: floatingWidget.isPeekVisible ? peekBar.x - floatingWidget.s(15) : 0
                    y: floatingWidget.isPeekVisible ? peekBar.y - floatingWidget.s(15) : 0
                    width: floatingWidget.isPeekVisible ? peekBar.width + floatingWidget.s(30) : 0
                    height: floatingWidget.isPeekVisible ? peekBar.height + floatingWidget.s(30) : 0
                }

                Region {
                    x: floatingWidget.isSidebarVisible ? floatingWidget.activeMaskAABB.x : 0
                    y: floatingWidget.isSidebarVisible ? floatingWidget.activeMaskAABB.y : 0
                    width: floatingWidget.isSidebarVisible ? floatingWidget.activeMaskAABB.width : 0
                    height: floatingWidget.isSidebarVisible ? floatingWidget.activeMaskAABB.height : 0
                }
            }

            // --- CLAMPED CENTERING LOGIC ---
            function safeClamp(pos, size, margin) {
                let minCenter = margin;
                let maxCenter = size - margin;
                if (minCenter <= maxCenter) {
                    return Math.max(minCenter, Math.min(maxCenter, pos));
                } else {
                    let ratio = Math.max(0, Math.min(1, pos / size));
                    return minCenter + ratio * (maxCenter - minCenter); 
                }
            }

            property real targetEdgeMargin: {
                let length = baseSidebarH;
                if (isExpanded) {
                    length += targetExpandedExtraLength;
                }
                return (length / 2) + outerCornerRadius + s(5);
            }

            property real clampedCenterX: safeClamp(currentPos, floatingWidget.width, targetEdgeMargin)
            property real clampedCenterY: safeClamp(currentPos, floatingWidget.height, targetEdgeMargin)

            // --- EDGE TRANSITION STATE MACHINE ---
            property string pendingEdge: ""
            property real pendingPos: 0
            property bool pendingWasExpanded: false
            property string pendingMode: "" 

            Timer {
                id: edgeTransitionTimer
                interval: 350
                onTriggered: {
                    floatingWidget.disableAnim = true;
                    floatingWidget.activeEdge = floatingWidget.pendingEdge;
                    floatingWidget.currentPos = floatingWidget.pendingPos;
                    teleportTimer.restart();
                }
            }

            Timer {
                id: teleportTimer
                interval: 32 
                onTriggered: {
                    floatingWidget.disableAnim = false;
                    if (floatingWidget.pendingMode === "sidebar") {
                        floatingWidget.isSidebarVisible = true;
                        floatingWidget.isExpanded = floatingWidget.pendingWasExpanded;
                        floatingWidget.isPeekVisible = false;
                        hideTimer.restart();
                    } else if (floatingWidget.pendingMode === "peek") {
                        floatingWidget.isPeekVisible = true;
                        floatingWidget.isSidebarVisible = false;
                        floatingWidget.isExpanded = false;
                    }
                    floatingWidget.pendingMode = "";
                }
            }

            // --- SLIDE-IN POPUP LOGIC & DYNAMIC HEIGHT SCALING ---

            property bool isSidebarVisible: false
            property bool isPeekVisible: false
            property bool disableAnim: false
            
            property string activeEdge: "left"
            property real currentPos: 0

            property real baseSidebarH: {
                let count = floatingWidget.tabCount;
                let activeTabH = count > 0 ? floatingWidget.h_ac : 0;
                let inactiveTabsH = Math.max(0, count - 1) * floatingWidget.h_in;
                let tabsSpacing = Math.max(0, count - 1) * floatingWidget.itemSpacing;
                
                let controlSpacing = count > 0 ? floatingWidget.itemSpacing : 0;
                let margins = floatingWidget.s(16); 
                
                return floatingWidget.controlAreaHeight + controlSpacing + activeTabH + inactiveTabsH + tabsSpacing + margins;
            }

            property real sidebarW: s(35)
            
            property real sidebarTargetX: {
                if (activeEdge === "left") return 0;
                if (activeEdge === "right") return floatingWidget.width - sidebarW;
                if (activeEdge === "bottom") return clampedCenterX - sidebarW / 2;
                return 0;
            }

            property real sidebarTargetY: {
                if (activeEdge === "left" || activeEdge === "right") return clampedCenterY - baseSidebarH / 2;
                if (activeEdge === "bottom") return floatingWidget.height - sidebarW / 2 - baseSidebarH / 2; 
                return 0;
            }

            property real targetRotation: {
                if (activeEdge === "left") return 0;
                if (activeEdge === "right") return 180;
                if (activeEdge === "bottom") return -90;
                return 0;
            }

            function showPeek(edge, pos) {
                // isSidebarVisible already covers "the panel is up"; also refusing while
                // pinned left a hidden pinned panel with no pointer route back.
                if (isSidebarVisible || pendingMode === "sidebar") return;

                if (activeEdge !== edge) {
                    if (isPeekVisible || edgeTransitionTimer.running) {
                        pendingEdge = edge;
                        pendingPos = pos;
                        pendingMode = "peek";
                        
                        if (!edgeTransitionTimer.running) {
                            isPeekVisible = false;
                            edgeTransitionTimer.restart();
                        }
                    } else {
                        disableAnim = true;
                        activeEdge = edge;
                        currentPos = pos;
                        pendingMode = "peek";
                        teleportTimer.restart();
                    }
                    return;
                } else {
                    if (edgeTransitionTimer.running) {
                        edgeTransitionTimer.stop();
                        pendingMode = "";
                    }
                }

                currentPos = pos;
                isPeekVisible = true;
                peekHideTimer.stop();
            }

            function showSidebar(edge, pos) {
                // Pinned only blocks re-showing a panel already up; refusing while hidden
                // left isSidebarVisible stuck false, so toggle() could never hide it again.
                if (isPinned && isSidebarVisible) return;

                if (activeEdge !== edge) {
                    if (isSidebarVisible || isExpanded || edgeTransitionTimer.running) {
                        pendingEdge = edge;
                        pendingPos = pos;
                        pendingMode = "sidebar";
                        
                        if (!edgeTransitionTimer.running) {
                            pendingWasExpanded = isExpanded;
                            isExpanded = false;
                            isSidebarVisible = false;
                            ipcGrace = false;
                            isPeekVisible = false;
                            edgeTransitionTimer.restart();
                        }
                    } else {
                        disableAnim = true;
                        activeEdge = edge;
                        currentPos = pos;
                        pendingMode = "sidebar";
                        pendingWasExpanded = false;
                        teleportTimer.restart(); 
                    }
                    return; 
                } else {
                    if (edgeTransitionTimer.running) {
                        edgeTransitionTimer.stop();
                        if (pendingMode === "sidebar") {
                            isExpanded = pendingWasExpanded;
                        }
                        pendingMode = "";
                    }
                }

                currentPos = pos;
                isSidebarVisible = true;
                isPeekVisible = false;
                hideTimer.restart();
            }

            Timer {
                id: peekHideTimer
                interval: 50
                onTriggered: {
                    if (typeof peekMouse !== "undefined" && peekMouse.pressed) {
                        peekHideTimer.restart();
                        return;
                    }
                    if (!peekMouse.containsMouse && 
                        !floatingWidget.edgeHovered) {
                        floatingWidget.isPeekVisible = false;
                    }
                }
            }

            Timer {
                id: hideTimer
                // 10s when opened via IPC (no pointer nearby), 3s just after a drag,
                // 800ms otherwise.
                interval: floatingWidget.ipcGrace ? floatingWidget.ipcGraceMs
                        : (floatingWidget.useGraceTimer ? 3000 : 800)
                onTriggered: {
                    if (floatingWidget.isPinned || floatingWidget.hasInputFocus) return;

                    if ((typeof sidebarDragArea !== "undefined" && sidebarDragArea.pressed) ||
                        (typeof peekMouse !== "undefined" && peekMouse.pressed) ||
                        (typeof gridMouseArea !== "undefined" && gridMouseArea.pressed)) {
                        hideTimer.restart();
                        return;
                    }

                    floatingWidget.isExpanded = false;
                    floatingWidget.isSidebarVisible = false;
                    floatingWidget.ipcGrace = false;
                    floatingWidget.useGraceTimer = false; // Reset grace state when finally hidden
                }
            }

            Timer {
                id: peekShowTimer
                interval: 300
                property string pendingShowEdge: ""
                property real pendingShowPos: 0
                onTriggered: {
                    if (floatingWidget.isSidebarVisible || floatingWidget.pendingMode === "sidebar") {
                        floatingWidget.showSidebar(pendingShowEdge, pendingShowPos);
                    } else {
                        floatingWidget.showPeek(pendingShowEdge, pendingShowPos);
                    }
                }
            }

            // --- EDGE TRIGGERS ---
            // Each edge's 1px strip is two segments, split around the dock's span (dockHere).
            Item {
                id: mainHitArea 
                anchors.fill: parent

                EdgeStrip { id: leftEdge;    host: floatingWidget; edge: "left";   x: 0;                                      y: 0;                                     width: 1;                                    height: floatingWidget.stripEnd("left") }
                EdgeStrip { id: leftEdgeB;   host: floatingWidget; edge: "left";   x: 0;                                      y: floatingWidget.stripResume("left");    width: 1;                                    height: floatingWidget.height - y }
                EdgeStrip { id: rightEdge;   host: floatingWidget; edge: "right";  x: floatingWidget.width - 1;               y: 0;                                     width: 1;                                    height: floatingWidget.stripEnd("right") }
                EdgeStrip { id: rightEdgeB;  host: floatingWidget; edge: "right";  x: floatingWidget.width - 1;               y: floatingWidget.stripResume("right");   width: 1;                                    height: floatingWidget.height - y }
                EdgeStrip { id: bottomEdge;  host: floatingWidget; edge: "bottom"; x: 0;                                      y: floatingWidget.height - 1;             width: floatingWidget.stripEnd("bottom");    height: 1 }
                EdgeStrip { id: bottomEdgeB; host: floatingWidget; edge: "bottom"; x: floatingWidget.stripResume("bottom");   y: floatingWidget.height - 1;             width: floatingWidget.width - x;             height: 1 }
            }

            // --- FLOATING PEEK BAR (DRAG HANDLE) ---
            Rectangle {
                id: peekBar
                // 10px smaller on each side = 20px total subtraction
                width: floatingWidget.activeEdge === "bottom" ? Math.max(floatingWidget.s(20), floatingWidget.baseSidebarH - floatingWidget.s(20)) : floatingWidget.s(12)
                height: floatingWidget.activeEdge === "bottom" ? floatingWidget.s(12) : Math.max(floatingWidget.s(20), floatingWidget.baseSidebarH - floatingWidget.s(20))
                radius: Math.min(floatingWidget.containerRadius, Math.min(width, height) / 2)
                
                color: Qt.rgba(mocha.base.r, mocha.base.g, mocha.base.b, 1.0)
                border.width: 0
                
                opacity: (floatingWidget.isPeekVisible && !floatingWidget.isSidebarVisible) ? (peekMouse.containsMouse || peekMouse.pressed ? 1.0 : 0.6) : 0.0
                scale: floatingWidget.isPeekVisible ? 1.0 : 0.6
                
                Behavior on opacity { NumberAnimation { duration: 250 } }
                Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }

                property real visualDragOffset: {
                    if (!peekMouse.pressed) return 0;
                    return Math.max(-floatingWidget.s(15), Math.min(peekMouse.currentDragDelta, floatingWidget.s(15))); 
                }

                x: {
                    let offscreen = 0, visibleX = 0;
                    if (floatingWidget.activeEdge === "left") {
                        offscreen = -width - floatingWidget.s(10);
                        visibleX = floatingWidget.s(4); 
                        return (floatingWidget.isPeekVisible ? visibleX : offscreen) + visualDragOffset;
                    }
                    if (floatingWidget.activeEdge === "right") {
                        offscreen = floatingWidget.width + floatingWidget.s(10);
                        visibleX = floatingWidget.width - width - floatingWidget.s(4); 
                        return (floatingWidget.isPeekVisible ? visibleX : offscreen) - visualDragOffset;
                    }
                    if (floatingWidget.activeEdge === "bottom") return clampedCenterX - width / 2;
                    return 0;
                }

                y: {
                    let offscreen = 0, visibleY = 0;
                    if (floatingWidget.activeEdge === "bottom") {
                        offscreen = floatingWidget.height + floatingWidget.s(10);
                        visibleY = floatingWidget.height - height - floatingWidget.s(4); 
                        return (floatingWidget.isPeekVisible ? visibleY : offscreen) - visualDragOffset;
                    }
                    if (floatingWidget.activeEdge === "left" || floatingWidget.activeEdge === "right") return clampedCenterY - height / 2;
                    return 0;
                }

                Behavior on x { enabled: !floatingWidget.disableAnim && !peekMouse.pressed; NumberAnimation { duration: 350; easing.type: Easing.OutExpo } }
                Behavior on y { enabled: !floatingWidget.disableAnim && !peekMouse.pressed; NumberAnimation { duration: 350; easing.type: Easing.OutExpo } }

                Rectangle {
                    anchors.centerIn: parent
                    width: floatingWidget.activeEdge === "bottom" ? floatingWidget.s(30) : floatingWidget.s(4)
                    height: floatingWidget.activeEdge === "bottom" ? floatingWidget.s(4) : floatingWidget.s(30)
                    radius: floatingWidget.s(2)
                    color: Qt.darker(mocha.mauve, 1.8)
                }

                MouseArea {
                    id: peekMouse
                    anchors.fill: parent
                    anchors.margins: -floatingWidget.s(15) 
                    hoverEnabled: true
                    enabled: floatingWidget.isPeekVisible || pressed
                    
                    property real startGlobalX: 0
                    property real startGlobalY: 0
                    property real currentDragDelta: 0

                    onEntered: { floatingWidget.isPeekVisible = true; peekHideTimer.stop(); }
                    onExited: { if (!pressed) peekHideTimer.restart(); }
                    
                    onPressed: mouse => { 
                        let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                        startGlobalX = gp.x; 
                        startGlobalY = gp.y;
                        currentDragDelta = 0;
                        floatingWidget.useGraceTimer = true; // Give grace time after drag interaction
                    }
                    
                    onPositionChanged: mouse => {
                        if (!pressed) return;
                        
                        let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                        let delta = 0;
                        
                        if (floatingWidget.activeEdge === "left") delta = gp.x - startGlobalX;
                        else if (floatingWidget.activeEdge === "right") delta = startGlobalX - gp.x;
                        else if (floatingWidget.activeEdge === "bottom") delta = startGlobalY - gp.y;

                        currentDragDelta = delta;

                        if (delta > floatingWidget.s(15) && !floatingWidget.isExpanded) {
                            floatingWidget.showSidebar(floatingWidget.activeEdge, floatingWidget.currentPos);
                            floatingWidget.isExpanded = true;
                        } else if (delta < -floatingWidget.s(10) && floatingWidget.isPeekVisible) {
                            floatingWidget.isPeekVisible = false;
                        }
                    }
                    
                    onReleased: { 
                        currentDragDelta = 0;
                        peekHideTimer.restart(); 
                    }
                    
                    onClicked: floatingWidget.showSidebar(floatingWidget.activeEdge, floatingWidget.currentPos)
                }
            }

            // The field paints the panel body and its edge coves; morphingBackground only carries the drag area.
            AttachedSurface {
                id: sidebarSurface
                kind: "floating"
                visible: sidebarContainer.visible && sidebarContainer.width > 0
                filletRadius: floatingWidget.outerCornerRadius > 0.5 ? floatingWidget.outerCornerRadius : 0
                edges: [floatingWidget.activeEdge]
                color: Qt.rgba(mocha.base.r, mocha.base.g, mocha.base.b, 0.85)
                readonly property real cardW: floatingWidget.sidebarW + floatingWidget.currentExtraWidth + floatingWidget.edgeBleed
                readonly property real cardH: floatingWidget.baseSidebarH + floatingWidget.currentExtraLength
                readonly property real cardRelX: -sidebarContainer.width / 2 - floatingWidget.edgeBleed
                readonly property real cardRelY: -cardH / 2
                readonly property real cx: sidebarContainer.x + sidebarContainer.width / 2
                readonly property real cy: sidebarContainer.y + sidebarContainer.height / 2
                readonly property real cr: floatingWidget.containerRadius
                rects: {
                    const rot = floatingWidget.targetRotation;
                    if (rot === 180) return [{ x: cx - cardRelX - cardW, y: cy - cardRelY - cardH, w: cardW, h: cardH, r: [cr, 0, 0, cr] }];
                    if (rot === -90) return [{ x: cx + cardRelY, y: cy - cardRelX - cardW, w: cardH, h: cardW, r: [cr, cr, 0, 0] }];
                    if (rot === 90) return [{ x: cx - cardRelY - cardH, y: cy + cardRelX, w: cardH, h: cardW, r: [0, 0, cr, cr] }];
                    return [{ x: cx + cardRelX, y: cy + cardRelY, w: cardW, h: cardH, r: [0, cr, cr, 0] }];
                }
            }

            // --- SIDEBAR CONTAINER ---
            Item {
                id: sidebarContainer
                
                width: floatingWidget.sidebarW
                height: floatingWidget.baseSidebarH

                transformOrigin: Item.Center
                rotation: floatingWidget.targetRotation
                Behavior on rotation { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 250; easing.type: Easing.OutExpo } }

                x: {
                    if (floatingWidget.isSidebarVisible) return floatingWidget.sidebarTargetX;
                    if (floatingWidget.activeEdge === "left") return -width - floatingWidget.s(20);
                    if (floatingWidget.activeEdge === "right") return floatingWidget.width + floatingWidget.s(20);
                    return floatingWidget.sidebarTargetX;
                }

                y: {
                    if (floatingWidget.isSidebarVisible) return floatingWidget.sidebarTargetY;
                    if (floatingWidget.activeEdge === "bottom") return floatingWidget.height + floatingWidget.s(10) - floatingWidget.baseSidebarH / 2 + floatingWidget.sidebarW / 2;
                    return floatingWidget.sidebarTargetY; 
                }

                Behavior on x { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 350; easing.type: Easing.OutExpo } }
                Behavior on y { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 350; easing.type: Easing.OutExpo } }

                Item {
                    id: morphOrigin
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    
                    width: floatingWidget.sidebarW + floatingWidget.currentExtraWidth
                    height: floatingWidget.baseSidebarH + floatingWidget.currentExtraLength

                    HoverHandler {
                        id: mainHoverTracker
                        onHoveredChanged: {
                            if (hovered) {
                                floatingWidget.useGraceTimer = false; // Reset grace period safely if they returned
                                floatingWidget.ipcGrace = false;      // pointer arrived — back to normal timing
                                hideTimer.stop();
                            } else {
                                floatingWidget.kickTimer();
                            }
                        }
                    }

                    Rectangle {
                        id: morphingBackground
                        x: -floatingWidget.edgeBleed
                        y: 0
                        width: parent.width + floatingWidget.edgeBleed
                        height: parent.height
                        radius: floatingWidget.containerRadius
                        topLeftRadius: 0
                        bottomLeftRadius: 0
                        topRightRadius: floatingWidget.containerRadius
                        bottomRightRadius: floatingWidget.containerRadius
                        color: "transparent"

                        MouseArea {
                            id: sidebarDragArea
                            anchors.fill: parent
                            anchors.margins: floatingWidget.isExpanded ? -floatingWidget.s(60) : -floatingWidget.s(15) 
                            // Hover has to reach the coves, or the panel hides under the pointer.
                            anchors.topMargin: anchors.margins - floatingWidget.outerCornerRadius
                            anchors.bottomMargin: anchors.margins - floatingWidget.outerCornerRadius
                            hoverEnabled: true
                            enabled: floatingWidget.isSidebarVisible 
                            
                            property real startGlobalX: 0
                            property real startGlobalY: 0

                            onEntered: hideTimer.stop()
                            onExited: { if (!pressed && !gridMouseArea.containsMouse) floatingWidget.kickTimer(); }
                            onPressed: mouse => { 
                                let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                startGlobalX = gp.x; 
                                startGlobalY = gp.y; 
                                floatingWidget.useGraceTimer = true; // Initiated a drag, enable 3s grace
                            }
                            onPositionChanged: mouse => {
                                if (!pressed) return;
                                let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                floatingWidget.evaluateDrag(startGlobalX, startGlobalY, gp.x, gp.y);
                            }
                            onReleased: { if (!containsMouse) floatingWidget.kickTimer(); }
                        }
                    }

                    Item {
                        id: expandedContainer
                        x: floatingWidget.sidebarW 
                        y: 0
                        height: parent.height
                        width: floatingWidget.currentExtraWidth
                        opacity: floatingWidget.expandProgress
                        clip: true 

                        component EmptyBlock : Rectangle {
                            radius: Radius.outer(floatingWidget.s(12)) 
                            color: Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.05)
                            border.width: 1
                            border.color: Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.08)
                            clip: true
                        }

                        // --- ADAPTIVE INNER COUNTER-ROTATION FIX ---
                        Item {
                            anchors.fill: parent
                            anchors.topMargin: floatingWidget.s(15)
                            anchors.bottomMargin: floatingWidget.s(15)
                            anchors.leftMargin: floatingWidget.s(15)
                            anchors.rightMargin: floatingWidget.s(15)
                            visible: floatingWidget.expandProgress > 0.01

                            Item {
                                anchors.centerIn: parent
                                width: floatingWidget.activeEdge === "bottom" ? parent.height : parent.width
                                height: floatingWidget.activeEdge === "bottom" ? parent.width : parent.height
                                rotation: floatingWidget.activeEdge === "right" ? 180 : (floatingWidget.activeEdge === "bottom" ? 90 : 0)

                                property real sp: floatingWidget.s(10) 
                                property real cw: Math.max(0, width) 
                                property real ch: Math.max(0, height)
                                
                                Repeater {
                                    model: floatingWidget.currentLayoutTemplate
                                    delegate: EmptyBlock {
                                        x: (modelData.x * parent.cw) + (modelData.x > 0 ? parent.sp / 2 : 0)
                                        y: (modelData.y * parent.ch) + (modelData.y > 0 ? parent.sp / 2 : 0)
                                        width: (modelData.w * parent.cw) - ((modelData.x > 0 ? parent.sp / 2 : 0) + ((modelData.x + modelData.w) < 0.99 ? parent.sp / 2 : 0))
                                        height: (modelData.h * parent.ch) - ((modelData.y > 0 ? parent.sp / 2 : 0) + ((modelData.y + modelData.h) < 0.99 ? parent.sp / 2 : 0))
                                    }
                                }
                            }
                        }

                        Repeater {
                            id: moduleRepeater
                            model: floatingWidget.tabModules

                            delegate: Loader {
                                id: contentLoader
                                z: 10
                                anchors.fill: parent
                                anchors.topMargin: floatingWidget.s(15)
                                anchors.bottomMargin: floatingWidget.s(15)
                                anchors.leftMargin: floatingWidget.s(15)
                                anchors.rightMargin: floatingWidget.s(15)

                                visible: index === floatingWidget.activeIndex && floatingWidget.expandProgress > 0.01
                                source: modelData
                                asynchronous: false

                                property var scaleFunc: floatingWidget.s
                                property var mochaColors: mocha 
                                property string activeEdge: floatingWidget.activeEdge 

                                property bool isCurrentTarget: index === floatingWidget.activeIndex
                                property real modWidth: (status === Loader.Ready && item && item.preferredWidth !== undefined) ? item.preferredWidth : floatingWidget.baseExpandedWidth
                                property real modExt: (status === Loader.Ready && item && item.preferredExtraLength !== undefined) ? item.preferredExtraLength : floatingWidget.baseExpandedExtraLength
                                
                                property var modLayout: {
                                    if (status === Loader.Ready && item && item.requestedLayoutTemplate !== undefined) {
                                        let req = item.requestedLayoutTemplate;
                                        if (typeof req === "number") {
                                            if (req === 0) return [ {x:0, y:0, w:0.5, h:0.5}, {x:0.5, y:0, w:0.5, h:0.5}, {x:0, y:0.5, w:0.5, h:0.5}, {x:0.5, y:0.5, w:0.5, h:0.5} ];
                                            else return [ {x:0, y:0, w:1, h:1} ]; 
                                        }
                                        return req; 
                                    }
                                    return [ {x:0, y:0, w:1, h:1} ];
                                }

                                function updateSizes() {
                                    if (isCurrentTarget) {
                                        floatingWidget.targetExpandedExtraLength = modExt;
                                        floatingWidget.expandedWidth = modWidth;
                                        floatingWidget.expandedExtraLength = modExt;
                                        floatingWidget.currentLayoutTemplate = modLayout;
                                    }
                                }

                                onLoaded: updateSizes()
                                onIsCurrentTargetChanged: updateSizes()
                                onModWidthChanged: updateSizes()
                                onModExtChanged: updateSizes()
                                onModLayoutChanged: updateSizes()
                                Component.onCompleted: updateSizes()
                            }
                        }

                        MouseArea {
                            id: gridMouseArea
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton 
                            hoverEnabled: true
                            
                            onEntered: hideTimer.stop()
                            onExited: { if (!sidebarDragArea.containsMouse) floatingWidget.kickTimer(); }
                            onWheel: wheel => {
                                let step = 0;
                                if (wheel.angleDelta.y > 0) step = floatingWidget.activeEdge === "right" ? 1 : -1;
                                else if (wheel.angleDelta.y < 0) step = floatingWidget.activeEdge === "right" ? -1 : 1;
                                
                                if (step !== 0) {
                                    floatingWidget.activeIndex = Math.max(0, Math.min(floatingWidget.tabCount - 1, floatingWidget.activeIndex + step));
                                }
                            }
                        }
                    }

                    // --- STATIC INNER LAYOUT WRAPPER (TABS) ---
                    Item {
                        id: staticContentWrapper
                        x: 0
                        anchors.verticalCenter: parent.verticalCenter 
                        width: floatingWidget.sidebarW
                        height: floatingWidget.baseSidebarH

                        Item {
                            anchors.fill: parent
                            anchors.margins: floatingWidget.s(8)

                            // --- CONTROL AREA (expand + pin buttons) ---
                            Item {
                                id: controlArea
                                width: parent.width
                                height: floatingWidget.controlAreaHeight
                                x: 0
                                y: floatingWidget.activeEdge === "left"
                                    ? 0
                                    : floatingWidget.getTargetY(floatingWidget.tabCount, floatingWidget.activeIndex)

                                Behavior on y {
                                    enabled: !floatingWidget.disableAnim
                                    NumberAnimation { duration: 350; easing.type: Easing.OutExpo }
                                }

                                // EXPAND BUTTON
                                Item {
                                    id: expandButton
                                    width: floatingWidget.buttonSize
                                    height: floatingWidget.buttonSize
                                    x: (parent.width - width) / 2
                                    y: floatingWidget.activeEdge === "left"
                                        ? floatingWidget.s(6)
                                        : parent.height - height - floatingWidget.s(6)

                                    rotation: floatingWidget.isExpanded ? 180 : 0
                                    Behavior on rotation { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }

                                    Item {
                                        anchors.fill: parent
                                        
                                        property color iconColor: floatingWidget.isExpanded ? mocha.mauve : 
                                                                  (expandMouse.pressed ? Qt.darker(mocha.mauve, 1.2) : 
                                                                  (expandMouse.containsMouse ? mocha.mauve : 
                                                                  Qt.tint(mocha.base, Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.3))))
                                                                  
                                        property real pivotX: parent.width / 2 - floatingWidget.s(4)

                                        Rectangle {
                                            width: floatingWidget.s(5)
                                            height: floatingWidget.s(5)
                                            radius: width / 2
                                            color: parent.iconColor
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: parent.pivotX - (width / 2)
                                            Behavior on color { ColorAnimation { duration: 200 } }
                                        }

                                        Rectangle {
                                            x: parent.pivotX
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: floatingWidget.s(13)
                                            height: floatingWidget.s(4.5)
                                            radius: height / 2
                                            transformOrigin: Item.Left
                                            rotation: 42
                                            color: parent.iconColor
                                            Behavior on color { ColorAnimation { duration: 200 } }
                                        }

                                        Rectangle {
                                            x: parent.pivotX
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: floatingWidget.s(13)
                                            height: floatingWidget.s(4.5)
                                            radius: height / 2
                                            transformOrigin: Item.Left
                                            rotation: -42
                                            color: parent.iconColor
                                            Behavior on color { ColorAnimation { duration: 200 } }
                                        }
                                    }

                                    MouseArea {
                                        id: expandMouse
                                        anchors.fill: parent
                                        hoverEnabled: true

                                        property real startGlobalX: 0
                                        property real startGlobalY: 0
                                        property bool isDragging: false

                                        onEntered: hideTimer.stop()
                                        onExited: floatingWidget.kickTimer()

                                        onPressed: mouse => {
                                            let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                            startGlobalX = gp.x;
                                            startGlobalY = gp.y;
                                            isDragging = false;
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed) return;
                                            let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                            let deltaX = Math.abs(gp.x - startGlobalX);
                                            let deltaY = Math.abs(gp.y - startGlobalY);
                                            if (deltaX > 5 || deltaY > 5) isDragging = true;
                                            floatingWidget.evaluateDrag(startGlobalX, startGlobalY, gp.x, gp.y);
                                        }
                                        onClicked: {
                                            if (!isDragging) {
                                                floatingWidget.isExpanded = !floatingWidget.isExpanded;
                                                floatingWidget.kickTimer();
                                            }
                                        }
                                    }
                                }

                                // PIN BUTTON
                                Rectangle {
                                    id: pinButton
                                    width: floatingWidget.buttonSize
                                    height: floatingWidget.buttonSize
                                    radius: width / 2
                                    x: (parent.width - width) / 2
                                    y: floatingWidget.activeEdge === "left"
                                        ? expandButton.y + expandButton.height + floatingWidget.s(8)
                                        : expandButton.y - height - floatingWidget.s(8)

                                    color: floatingWidget.isPinned
                                        ? mocha.mauve
                                        : (pinMouse.pressed
                                            ? Qt.rgba(mocha.mauve.r, mocha.mauve.g, mocha.mauve.b, 0.4)
                                            : (pinMouse.containsMouse
                                                ? Qt.rgba(mocha.mauve.r, mocha.mauve.g, mocha.mauve.b, 0.25)
                                                : "transparent"))
                                    border.width: floatingWidget.s(2)
                                    border.color: floatingWidget.isPinned
                                        ? mocha.mauve
                                        : Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.2)
                                    
                                    Behavior on color { ColorAnimation { duration: 200 } }
                                    Behavior on border.color { ColorAnimation { duration: 200 } }

                                    MouseArea {
                                        id: pinMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        
                                        property real startGlobalX: 0
                                        property real startGlobalY: 0
                                        property bool isDragging: false

                                        onEntered: hideTimer.stop()
                                        onExited: floatingWidget.kickTimer()
                                        
                                        onPressed: mouse => { 
                                            let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                            startGlobalX = gp.x; 
                                            startGlobalY = gp.y; 
                                            isDragging = false;
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed) return;
                                            let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                            let deltaX = Math.abs(gp.x - startGlobalX);
                                            let deltaY = Math.abs(gp.y - startGlobalY);
                                            if (deltaX > 5 || deltaY > 5) isDragging = true;
                                            floatingWidget.evaluateDrag(startGlobalX, startGlobalY, gp.x, gp.y);
                                        }
                                        onClicked: {
                                            if (!isDragging) {
                                                floatingWidget.isPinned = !floatingWidget.isPinned;
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                id: activeHighlight
                                x: 0
                                width: parent.width
                                z: 0
                                radius: Radius.inner(floatingWidget.s(7), width / 2) 
                                color: mocha.mauve

                                property int prevIdx: 0
                                property int curIdx: floatingWidget.activeIndex

                                onCurIdxChanged: {
                                    if (curIdx > prevIdx) { bottomAnim.duration = 200; topAnim.duration = 350; } 
                                    else if (curIdx < prevIdx) { topAnim.duration = 200; bottomAnim.duration = 350; }
                                    prevIdx = curIdx;
                                }

                                property real targetTop: floatingWidget.barOffsetY + floatingWidget.getTargetY(curIdx, curIdx)
                                property real targetBottom: targetTop + floatingWidget.h_ac

                                property real actualTop: targetTop
                                property real actualBottom: targetBottom

                                Behavior on actualTop { NumberAnimation { id: topAnim; duration: 250; easing.type: Easing.OutExpo } }
                                Behavior on actualBottom { NumberAnimation { id: bottomAnim; duration: 250; easing.type: Easing.OutExpo } }

                                y: actualTop
                                height: actualBottom - actualTop
                            }

                            Repeater {
                                model: floatingWidget.tabCount
                                delegate: Rectangle {
                                    id: barPill
                                    property bool isActive: floatingWidget.activeIndex === index
                                    property bool isHovered: barMouse.containsMouse
                                    property bool isPressed: barMouse.pressed
                                    
                                    x: 0
                                    width: parent.width
                                    radius: Radius.inner(floatingWidget.s(7), width / 2) 
                                    z: 1 

                                    y: floatingWidget.barOffsetY + floatingWidget.getTargetY(index, floatingWidget.activeIndex)
                                    Behavior on y { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 350; easing.type: Easing.OutExpo } }

                                    height: isActive ? floatingWidget.h_ac : floatingWidget.h_in
                                    Behavior on height { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 350; easing.type: Easing.OutExpo } }

                                    color: isActive ? "transparent" : (isPressed ? Qt.rgba(mocha.mauve.r, mocha.mauve.g, mocha.mauve.b, 0.4) : (isHovered ? Qt.rgba(mocha.mauve.r, mocha.mauve.g, mocha.mauve.b, 0.25) : Qt.rgba(mocha.text.r, mocha.text.g, mocha.text.b, 0.15)))
                                    Behavior on color { ColorAnimation { duration: 250 } }

                                    scale: isActive ? 1.0 : (isPressed ? 0.95 : (isHovered ? 1.05 : 1.0))
                                    Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutBack } }

                                    Item {
                                        anchors.centerIn: parent
                                        width: parent.width
                                        height: parent.width
                                        visible: opacity > 0.001
                                        opacity: barPill.isActive ? 0.0 : 1.0
                                        Behavior on opacity { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 200 } }

                                        Text {
                                            anchors.centerIn: parent
                                            text: floatingWidget.tabInfo(index).icon
                                            font.family: Fonts.icons
                                            font.pixelSize: floatingWidget.s(14)
                                            font.bold: true
                                            color: barPill.isHovered ? mocha.text : mocha.subtext0
                                            rotation: floatingWidget.activeEdge === "right" ? 180 : (floatingWidget.activeEdge === "bottom" ? 90 : (floatingWidget.activeEdge === "top" ? -90 : 0))
                                        }
                                    }

                                    Item {
                                        anchors.centerIn: parent
                                        width: parent.width
                                        height: parent.height
                                        visible: opacity > 0.001
                                        opacity: barPill.isActive ? 1.0 : 0.0
                                        clip: true
                                        Behavior on opacity { enabled: !floatingWidget.disableAnim; NumberAnimation { duration: 200 } }

                                        Text {
                                            anchors.centerIn: parent
                                            text: floatingWidget.tabInfo(index).name
                                            font.family: Fonts.ui
                                            font.pixelSize: floatingWidget.s(10)
                                            font.weight: Font.Bold
                                            color: mocha.crust
                                            rotation: (floatingWidget.activeEdge === "right" || floatingWidget.activeEdge === "bottom") ? 90 : -90
                                        }
                                    }

                                    MouseArea {
                                        id: barMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        
                                        property real startGlobalX: 0
                                        property real startGlobalY: 0
                                        property bool isDragging: false
                                        
                                        onEntered: { floatingWidget.hoveredBars++; hideTimer.stop(); }
                                        onExited: { floatingWidget.hoveredBars = Math.max(0, floatingWidget.hoveredBars - 1); floatingWidget.kickTimer(); }
                                        
                                        onPressed: mouse => { 
                                            let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                            startGlobalX = gp.x; 
                                            startGlobalY = gp.y; 
                                            isDragging = false;
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed) return;
                                            let gp = mapToItem(mainHitArea, mouse.x, mouse.y);
                                            let deltaX = Math.abs(gp.x - startGlobalX);
                                            let deltaY = Math.abs(gp.y - startGlobalY);
                                            if (deltaX > 5 || deltaY > 5) isDragging = true;
                                            floatingWidget.evaluateDrag(startGlobalX, startGlobalY, gp.x, gp.y);
                                        }
                                        onClicked: {
                                            if (!isDragging) {
                                                if (!barPill.isActive) floatingWidget.activeIndex = index; 
                                                else floatingWidget.isExpanded = !floatingWidget.isExpanded;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // One segment of an edge strip. Declared on the root, it cannot see the delegate's
    // ids: everything it needs comes through host.
    component EdgeStrip : MouseArea {
        required property var host
        required property string edge
        hoverEnabled: true
        function at(mx, my) { return edge === "bottom" ? mx + x : my + y }
        onEntered: host.edgeEntered(edge, at(mouseX, mouseY))
        onPositionChanged: mouse => host.edgeMoved(edge, at(mouse.x, mouse.y))
        onExited: host.edgeExited()
    }
}
