pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property bool drawerEnabled: Config.utilities.enabled
    readonly property bool quickTogglesEnabled: root.drawerEnabled && Config.utilities.showQuickToggles

    title: qsTr("Quick toggle panel")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Trigger")

            ToggleRow {
                text: qsTr("Enabled")
                reset: ({ node: GlobalConfig.utilities, setting: "enabled" })
                checked: Config.utilities.enabled
                onToggled: GlobalConfig.utilities.enabled = checked
            }

            ToggleRow {
                Layout.fillWidth: true
                enabled: root.drawerEnabled
                text: qsTr("Show on hover")
                subtext: qsTr("Reveal when the cursor reaches the screen edge")
                reset: ({ node: GlobalConfig.utilities, setting: "showOnHover" })
                checked: Config.utilities.showOnHover
                onToggled: GlobalConfig.utilities.showOnHover = checked
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Hover trigger depth")
                subtext: qsTr("Distance in from the screen edge that opens the quick toggles")
                enabled: root.drawerEnabled && Config.utilities.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities, setting: "hoverThickness" })
                value: Config.utilities.hoverThickness
                from: 1
                to: 100
                stepSize: 1
                onMoved: v => GlobalConfig.utilities.hoverThickness = v
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Hover trigger width")
                subtext: qsTr("How much of that edge opens the quick toggles, as a percentage of their width")
                enabled: root.drawerEnabled && Config.utilities.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities, setting: "hoverWidth" })
                value: Config.utilities.hoverWidth
                from: 10
                to: 100
                stepSize: 5
                onMoved: v => GlobalConfig.utilities.hoverWidth = v
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Hover open delay")
                subtext: qsTr("Milliseconds the cursor has to stay in the trigger area before opening")
                enabled: root.drawerEnabled && Config.utilities.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities, setting: "hoverDelay" })
                value: Config.utilities.hoverDelay
                from: 0
                to: 1000
                stepSize: 50
                onMoved: v => GlobalConfig.utilities.hoverDelay = v
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Glow brightness")
                subtext: qsTr("How bright the edge glows while the hover delay counts down")
                enabled: root.drawerEnabled && Config.utilities.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities, setting: "glowBrightness" })
                value: Config.utilities.glowBrightness
                from: 0
                to: 100
                stepSize: 5
                onMoved: v => GlobalConfig.utilities.glowBrightness = v
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Drag threshold")
                subtext: qsTr("Pixels dragged before the quick toggle opens")
                enabled: root.drawerEnabled
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities, setting: "dragThreshold" })
                value: Config.utilities.dragThreshold
                from: 0
                to: 200
                stepSize: 5
                onMoved: v => GlobalConfig.utilities.dragThreshold = v
            }
        }

        SettingsSection {
            title: qsTr("Panel content")
            enabled: root.drawerEnabled
            disabledReason: qsTr("Turn on Enabled above to change these.")

            ToggleRow {
                text: qsTr("Screen Capture")
                subtext: qsTr("Show the screen capture card")
                reset: ({ node: GlobalConfig.utilities, setting: "showScreenRecorder" })
                checked: Config.utilities.showScreenRecorder
                onToggled: GlobalConfig.utilities.showScreenRecorder = checked
            }

            ToggleRow {
                text: qsTr("GIF Recorder")
                subtext: qsTr("Show the Record GIF option in the recorder menu")
                reset: ({ node: GlobalConfig.utilities, setting: "showGifRecorder" })
                checked: Config.utilities.showGifRecorder
                onToggled: GlobalConfig.utilities.showGifRecorder = checked
            }

            ToggleRow {
                text: qsTr("Quick Share")
                subtext: qsTr("Show the Quick Share card while it is enabled")
                reset: ({ node: GlobalConfig.utilities, setting: "showQuickShare" })
                checked: Config.utilities.showQuickShare
                onToggled: GlobalConfig.utilities.showQuickShare = checked
            }

            ToggleRow {
                text: qsTr("Quick Toggles")
                subtext: qsTr("Show the Quick Toggles card")
                reset: ({ node: GlobalConfig.utilities, setting: "showQuickToggles" })
                checked: Config.utilities.showQuickToggles
                onToggled: GlobalConfig.utilities.showQuickToggles = checked
            }
        }

        SettingsSection {
            title: qsTr("Quick toggles")
            enabled: root.quickTogglesEnabled
            disabledReason: root.drawerEnabled ? qsTr("Turn on Quick Toggles above to change these.") : qsTr("Turn on Enabled above to change these.")
            description: qsTr("Drag a row to change its order. Use the switch to show or hide a toggle in the panel.")

            action: SectionAction {
                visible: root.quickTogglesEnabled && !QuickToggleRegistry.isDefault
                text: qsTr("Reset to defaults")
                onClicked: QuickToggleRegistry.resetToDefaults()
            }

            StepperRow {
                label: qsTr("Toggles per page")
                subtext: qsTr("Entries shown on each page of the drawer")
                reset: ({ node: GlobalConfig.utilities, setting: "quickTogglesPerPage" })
                value: Config.utilities.quickTogglesPerPage ?? 6
                from: 2
                to: 12
                stepSize: 1
                onMoved: value => GlobalConfig.utilities.quickTogglesPerPage = Math.round(value)
            }

            ListEditor {
                id: toggles

                function labelFor(item: var): string {
                    return item.label;
                }

                function toggledFor(item: var): bool {
                    return item.enabled;
                }

                function disabledFor(item: var): bool {
                    return !item.available;
                }

                function subtextFor(item: var): string {
                    if (!item.available)
                        return qsTr("%1 · %2").arg(item.group).arg(item.unavailableReason);
                    return item.group;
                }

                allowRemove: false
                allowToggle: true
                values: QuickToggleRegistry.entries
                onItemMoved: (from, to) => QuickToggleRegistry.move(from, to)
                onItemToggled: (index, checked) => {
                    const entry = QuickToggleRegistry.entries[index];
                    if (entry && entry.available)
                        QuickToggleRegistry.setEnabled(entry.id, checked);
                }

                leadingComponent: Component {
                    MaterialIcon {
                        property var modelData: null
                        property int itemIndex: -1

                        text: modelData?.icon ?? "toggle_on"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }
                }
            }
        }
    }
}
