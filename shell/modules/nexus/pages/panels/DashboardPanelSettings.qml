pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Dashboard settings")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            firstGroup: true
            title: qsTr("Behavior & Visibility")
            enabled: Config.dashboard.enabled
            disabledReason: qsTr("Turn on Dashboard to change these.")

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Show on hover")
                subtext: qsTr("Reveal when the cursor reaches the screen edge")
                reset: ({ node: GlobalConfig.dashboard, setting: "showOnHover" })
                checked: Config.dashboard.showOnHover
                onToggled: GlobalConfig.dashboard.showOnHover = checked
            }

            StepperRow {
                label: qsTr("Hover trigger depth")
                subtext: qsTr("Distance in from the screen edge that opens the dashboard")
                enabled: Config.dashboard.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.dashboard, setting: "hoverThickness" })
                value: Config.dashboard.hoverThickness
                from: 1
                to: 100
                stepSize: 1
                onMoved: v => GlobalConfig.dashboard.hoverThickness = v
            }

            StepperRow {
                label: qsTr("Hover trigger width")
                subtext: qsTr("How much of the top edge opens the dashboard, as a percentage of its width")
                enabled: Config.dashboard.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.dashboard, setting: "hoverWidth" })
                value: Config.dashboard.hoverWidth
                from: 10
                to: 100
                stepSize: 5
                onMoved: v => GlobalConfig.dashboard.hoverWidth = v
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Hover open delay")
                subtext: qsTr("Milliseconds the cursor has to stay in the trigger area before opening")
                enabled: Config.dashboard.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.dashboard, setting: "hoverDelay" })
                value: Config.dashboard.hoverDelay
                from: 0
                to: 1000
                stepSize: 50
                onMoved: v => GlobalConfig.dashboard.hoverDelay = v
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Glow brightness")
                subtext: qsTr("How bright the edge glows while the hover delay counts down")
                enabled: Config.dashboard.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.dashboard, setting: "glowBrightness" })
                value: Config.dashboard.glowBrightness
                from: 0
                to: 100
                stepSize: 5
                onMoved: v => GlobalConfig.dashboard.glowBrightness = v
            }

            StepperRow {
                label: qsTr("Drag threshold")
                subtext: qsTr("Pixels dragged before the dashboard opens")
                reset: ({ node: GlobalConfig.dashboard, setting: "dragThreshold" })
                value: Config.dashboard.dragThreshold
                from: 0
                to: 200
                stepSize: 5
                onMoved: v => GlobalConfig.dashboard.dragThreshold = v
            }
        }

        SettingsSection {
            title: qsTr("Extra Tabs")
            enabled: Config.dashboard.enabled
            disabledReason: qsTr("Turn on Dashboard to change these.")

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Weather")
                reset: ({ node: GlobalConfig.dashboard, setting: "showWeather" })
                checked: Config.dashboard.showWeather
                onToggled: GlobalConfig.dashboard.showWeather = checked
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Notes")
                reset: ({ node: GlobalConfig.dashboard, setting: "showNotes" })
                checked: Config.dashboard.showNotes
                onToggled: GlobalConfig.dashboard.showNotes = checked
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Terminal")
                reset: ({ node: GlobalConfig.dashboard, setting: "showTerminal" })
                checked: Config.dashboard.showTerminal
                onToggled: GlobalConfig.dashboard.showTerminal = checked
            }
        }
    }
}
