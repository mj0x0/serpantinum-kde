// Shim, not a port: upstream's AppMatcher is a 157-line window-class index built off
// DesktopEntries. Only these two icon helpers are ported, verbatim from
// singletons/system/AppMatcher.qml:132-148, so the ported faces stay byte-identical.
pragma Singleton

import QtQuick
import Quickshell

Singleton {
    id: root

    function iconSource(icon) {
        let ic = String(icon || "");
        if (ic === "") return "";
        if (ic.startsWith("file://") || ic.startsWith("image://") || ic.startsWith("http://") || ic.startsWith("https://")) return ic;
        if (ic.startsWith("/")) return "file://" + ic;
        return "image://icon/" + ic.replace(/\.(png|svg|xpm|ico)$/i, "");
    }

    property var missingIconCache: ({})

    function iconMissing(source) {
        let src = String(source || "");
        if (!src.startsWith("image://icon/") || src.indexOf("?") !== -1) return false;
        let name = src.substring(13);
        if (root.missingIconCache[name] === undefined) root.missingIconCache[name] = Quickshell.iconPath(name, true) === "";
        return root.missingIconCache[name];
    }
}
