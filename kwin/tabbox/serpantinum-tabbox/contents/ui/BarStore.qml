// The shell publishes the bar's live geometry here, in the runtime dir.
import QtCore

Settings {
    location: StandardPaths.writableLocation(StandardPaths.RuntimeLocation)
              + "/quickshell/bar-state.conf"
}
