pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import qs.modules.osd.floating

PageBase {
    id: root

    readonly property list<MenuItem> styleItems: [
        MenuItem {
            property string value: "default"

            text: qsTr("Default")
        },
        MenuItem {
            property string value: "pill"

            text: qsTr("Pill / Dynamic Island")
        },
        MenuItem {
            property string value: "compact"

            text: qsTr("Compact Slider")
        },
        MenuItem {
            property string value: "radial"

            text: qsTr("Radial dial")
        },
        MenuItem {
            property string value: "card"

            text: qsTr("Elevated Card")
        },
        MenuItem {
            property string value: "bar"

            text: qsTr("Minimal Bar")
        }
    ]

    readonly property list<MenuItem> sliderAnimationItems: [
        MenuItem {
            property string value: "default"

            text: qsTr("Default")
        },
        MenuItem {
            property string value: "fast"

            text: qsTr("Fast")
        },
        MenuItem {
            property string value: "instant"

            text: qsTr("Instant")
        }
    ]

    readonly property list<MenuItem> positionItems: [
        MenuItem {
            property string value: "bottom"

            text: qsTr("Bottom Center")
        },
        MenuItem {
            property string value: "top"

            text: qsTr("Top Center")
        },
        MenuItem {
            property string value: "center"

            text: qsTr("Center")
        },
        MenuItem {
            property string value: "right"

            text: qsTr("Right Side")
        },
        MenuItem {
            property string value: "left"

            text: qsTr("Left Side")
        }
    ]

    title: qsTr("OSD")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Design & Style")
            enabled: Config.osd.enabled
            disabledReason: qsTr("Turn on Enabled below to change these.")

            SelectRow {
                label: qsTr("Design")
                subtext: qsTr("Visual style for hardware buttons (volume, brightness)")
                menuItems: root.styleItems
                active: {
                    for (let i = 0; i < root.styleItems.length; i++) {
                        if (root.styleItems[i].value === GlobalConfig.osd.style)
                            return root.styleItems[i];
                    }
                    return root.styleItems[0];
                }
                fallbackIcon: "tune"
                onSelected: item => GlobalConfig.osd.style = item.value
            }

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 140

                OsdPreview {
                    anchors.centerIn: parent
                    style: GlobalConfig.osd.style
                }
            }

            RowButton {
                icon: "play_arrow"
                text: qsTr("Test OSD on screen")
                subtext: qsTr("Trigger a live test of the current OSD design")
                onClicked: Audio.volumeChanged()
            }

            SelectRow {
                visible: GlobalConfig.osd.style !== "default"
                label: qsTr("Screen placement")
                subtext: qsTr("Where the floating indicator appears")
                menuItems: root.positionItems
                active: {
                    for (let i = 0; i < root.positionItems.length; i++) {
                        if (root.positionItems[i].value === GlobalConfig.osd.position)
                            return root.positionItems[i];
                    }
                    return root.positionItems[0];
                }
                fallbackIcon: "dashboard_customize"
                onSelected: item => GlobalConfig.osd.position = item.value
            }
        }

        SettingsSection {
            title: qsTr("Monitors")

            ToggleRow {
                text: qsTr("Enabled")
                subtext: qsTr("Enable on-screen display popups")
                reset: ({ node: GlobalConfig.osd, setting: "enabled" })
                checked: Config.osd.enabled
                onToggled: GlobalConfig.osd.enabled = checked
            }

            ToggleRow {
                enabled: Config.osd.enabled
                text: qsTr("Volume")
                subtext: qsTr("Show indicator on speaker volume changes")
                reset: ({ node: GlobalConfig.osd, setting: "enableVolume" })
                checked: Config.osd.enableVolume
                onToggled: GlobalConfig.osd.enableVolume = checked
            }

            ToggleRow {
                enabled: Config.osd.enabled
                text: qsTr("Microphone")
                subtext: qsTr("Show indicator on microphone volume changes")
                reset: ({ node: GlobalConfig.osd, setting: "enableMicrophone" })
                checked: Config.osd.enableMicrophone
                onToggled: GlobalConfig.osd.enableMicrophone = checked
            }

            ToggleRow {
                enabled: Config.osd.enabled
                text: qsTr("Brightness")
                subtext: qsTr("Show indicator on display brightness changes")
                reset: ({ node: GlobalConfig.osd, setting: "enableBrightness" })
                checked: Config.osd.enableBrightness
                onToggled: GlobalConfig.osd.enableBrightness = checked
            }

            ToggleRow {
                enabled: Config.osd.enabled
                text: qsTr("Show over fullscreen apps")
                subtext: qsTr("Display indicator over fullscreen applications")
                reset: ({ node: GlobalConfig.osd, setting: "showInFullscreen" })
                checked: Config.osd.showInFullscreen
                onToggled: GlobalConfig.osd.showInFullscreen = checked
            }
        }

        SettingsSection {
            title: qsTr("Timing")
            enabled: Config.osd.enabled
            disabledReason: qsTr("Turn on Enabled above to change these.")

            StepperRow {
                label: qsTr("Hide delay")
                subtext: qsTr("Seconds before the indicator hides")
                reset: ({ node: GlobalConfig.osd, setting: "hideDelay" })
                value: Config.osd.hideDelay / 1000
                from: 1
                to: 10
                stepSize: 1
                onMoved: value => GlobalConfig.osd.hideDelay = Math.round(value * 1000)
            }

            SelectRow {
                label: qsTr("Slider animation")
                subtext: qsTr("Animation speed for volume/mic/brightness sliders")
                menuItems: root.sliderAnimationItems
                active: {
                    for (let i = 0; i < root.sliderAnimationItems.length; i++) {
                        if (root.sliderAnimationItems[i].value === Config.osd.sliderAnimation)
                            return root.sliderAnimationItems[i];
                    }
                    return root.sliderAnimationItems[0];
                }
                fallbackIcon: "tune"
                onSelected: item => GlobalConfig.osd.sliderAnimation = item.value
            }
        }

        SettingsSection {
            title: qsTr("Edge drawer")
            enabled: Config.osd.enabled
            disabledReason: qsTr("Turn on Enabled above to change these.")

            ToggleRow {
                text: qsTr("Show on hover")
                subtext: qsTr("Reveal the edge drawer when the cursor reaches the screen edge")
                reset: ({ node: GlobalConfig.osd, setting: "showOnHover" })
                checked: Config.osd.showOnHover
                onToggled: GlobalConfig.osd.showOnHover = checked
            }

            StepperRow {
                label: qsTr("Depth")
                subtext: qsTr("Distance from the screen edge to trigger the drawer")
                reset: ({ node: GlobalConfig.osd, setting: "hoverThickness" })
                value: Config.osd.hoverThickness
                from: 1
                to: 100
                stepSize: 1
                enabled: Config.osd.enabled && Config.osd.showOnHover
                opacity: enabled ? 1 : 0.5
                onMoved: value => GlobalConfig.osd.hoverThickness = value
            }

            StepperRow {
                label: qsTr("Height")
                subtext: qsTr("Portion of the edge that responds to hover")
                reset: ({ node: GlobalConfig.osd, setting: "hoverWidth" })
                value: Config.osd.hoverWidth
                from: 10
                to: 100
                stepSize: 5
                enabled: Config.osd.enabled && Config.osd.showOnHover
                opacity: enabled ? 1 : 0.5
                onMoved: value => GlobalConfig.osd.hoverWidth = value
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Open delay")
                subtext: qsTr("Milliseconds the cursor has to stay at the edge before the drawer opens")
                enabled: Config.osd.enabled && Config.osd.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.osd, setting: "hoverDelay" })
                value: Config.osd.hoverDelay
                from: 0
                to: 1000
                stepSize: 50
                onMoved: value => GlobalConfig.osd.hoverDelay = value
            }

            StepperRow {
                Layout.fillWidth: true
                label: qsTr("Glow brightness")
                subtext: qsTr("How bright the edge glows while the open delay counts down")
                enabled: Config.osd.enabled && Config.osd.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.osd, setting: "glowBrightness" })
                value: Config.osd.glowBrightness
                from: 0
                to: 100
                stepSize: 5
                onMoved: value => GlobalConfig.osd.glowBrightness = value
            }
        }
    }
}
