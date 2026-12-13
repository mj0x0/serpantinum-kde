// location (a URL), never fileName, and no declared properties, or QSettings writes back.
import QtCore

Settings {
    location: StandardPaths.writableLocation(StandardPaths.HomeLocation)
              + "/.local/state/quickshell/generated/kwin-switcher.conf"
}
