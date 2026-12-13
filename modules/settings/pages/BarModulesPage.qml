import ".."
import "../../../services/settings"
import QtQuick
import QtQuick.Layouts

SettingsPage {
    id: page

    BarAccentsCard { host: page.host }
    BarMenuCard { host: page.host }
    BarWorkspacesCard { host: page.host }
    BarTimeDateCard { host: page.host }
    BarSysmonCard { host: page.host }
    BarBatteryCard { host: page.host }
    BarMediaCard { host: page.host }
    BarVisualizerCard { host: page.host }
    BarNetworkCard { host: page.host }
    BarBluetoothCard { host: page.host }
    BarVolumeCard { host: page.host }
    BarKeyboardCard { host: page.host }
    BarWellbeingCard { host: page.host }
}
