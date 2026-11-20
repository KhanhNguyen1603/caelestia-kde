pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus
import qs.modules.launcher.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property bool dirty: {
        const nodes = [GlobalConfig.appearance, GlobalConfig.border, GlobalConfig.appearance.rounding, GlobalConfig.appearance.transparency, GlobalConfig.appearance.anim.durations];
        return nodes.some(n => n.overrides.length > 0);
    }

    isSubPage: true
    title: qsTr("Theme & Effects")

    headerActions: [
        IconTextButton {
            text: qsTr("Restart shell")
            icon: "restart_alt"
            type: TextButton.Filled
            onClicked: Launch.exec(["bash", "-c", `bash "${Quickshell.shellPath("scripts/restart_shell.sh")}"; sleep 1; caelestia shell nexus openPage appearance appearance`])
        },
        IconTextButton {
            id: resetBtn

            property bool armed: false

            text: resetBtn.armed ? qsTr("Sure?") : qsTr("Reset theme")
            icon: "restart_alt"
            type: TextButton.Tonal
            enabled: root.dirty || resetBtn.armed
            onClicked: {
                if (resetBtn.armed) {
                    resetBtn.armed = false;
                    resetArmTimer.stop();
                    GlobalConfig.resetOption("appearance");
                    GlobalConfig.resetOption("border");
                } else {
                    resetBtn.armed = true;
                    resetArmTimer.start();
                }
            }

            Timer {
                id: resetArmTimer

                interval: 3000
                onTriggered: resetBtn.armed = false
            }
        }
    ]

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            id: bbdxContainer

            property bool isBbdxEnabled: false

            title: qsTr("Theme")

            Process {
                id: bbdxCheck

                command: ["bash", "-c", "kreadconfig6 --file kwinrc --group Plugins --key better_blur_dxEnabled"]
                running: true
                stdout: StdioCollector {
                    onStreamFinished: bbdxContainer.isBbdxEnabled = text.trim() === "true"
                }
            }

            Process {
                id: bbdxFixProcess

                command: ["bash", Quickshell.shellDir + "/scripts/bbdx-window-classes.sh"]
            }

            ToggleRow {
                reset: ({ node: GlobalConfig.appearance, setting: "pitchBlack" })
                text: qsTr("Bezel blend")
                subtext: qsTr("Paint the shell pure black so it disappears into the display bezel")
                checked: GlobalConfig.appearance.pitchBlack
                onToggled: GlobalConfig.appearance.pitchBlack = checked
            }

            ToggleRow {
                reset: ({ node: GlobalConfig.appearance.transparency, setting: "enabled" })
                text: qsTr("Transparency")
                subtext: qsTr("Enable transparency across the shell")
                checked: GlobalConfig.appearance.transparency.enabled
                onToggled: {
                    GlobalConfig.appearance.transparency.enabled = checked
                    if (!checked) {
                        GlobalConfig.appearance.blur = false
                    }
                }
            }
        }

        SettingsSection {
            title: qsTr("Blur & opacity")
            enabled: GlobalConfig.appearance.transparency.enabled
            disabledReason: qsTr("Turn on Transparency above to change these.")

            StepperRow {
                reset: ({ node: GlobalConfig.appearance.transparency, setting: "base" })
                label: qsTr("Base opacity")
                value: GlobalConfig.appearance.transparency.base
                from: 0.0
                to: 1.0
                stepSize: 0.05
                onMoved: v => GlobalConfig.appearance.transparency.base = v
            }

            StepperRow {
                reset: ({ node: GlobalConfig.appearance.transparency, setting: "layers" })
                label: qsTr("Layers opacity")
                badge: qsTr("Restart")
                value: GlobalConfig.appearance.transparency.layers
                from: 0.0
                to: 1.0
                stepSize: 0.05
                onMoved: v => GlobalConfig.appearance.transparency.layers = v
            }

            ToggleRow {
                reset: ({ node: GlobalConfig.appearance, setting: "blur" })
                text: qsTr("Background blur")
                beta: true
                subtext: bbdxContainer.isBbdxEnabled ? qsTr("Has no effect while Better Blur dx is on") : qsTr("Frost the background behind the shell's surfaces")
                checked: bbdxContainer.isBbdxEnabled ? true : GlobalConfig.appearance.blur
                enabled: GlobalConfig.appearance.transparency.enabled && !bbdxContainer.isBbdxEnabled
                onToggled: {
                    bbdxFixProcess.running = true;
                    GlobalConfig.appearance.blur = checked
                    if (GlobalConfig.appearance.transparency.enabled && checked) {
                        GlobalConfig.appearance.transparency.enabled = false
                        blurHackTimer.start()
                    }
                }

                Timer {
                    id: blurHackTimer

                    interval: 50
                    onTriggered: GlobalConfig.appearance.transparency.enabled = true
                }
            }

            ToggleRow {
                reset: ({ node: GlobalConfig.appearance, setting: "blurMask" })
                text: qsTr("High quality blur masks")
                subtext: qsTr("Off uses KWin's faster blur")
                checked: GlobalConfig.appearance.blurMask
                enabled: GlobalConfig.appearance.transparency.enabled && GlobalConfig.appearance.blur
                onToggled: GlobalConfig.appearance.blurMask = checked
            }
        }

        SettingsSection {
            title: qsTr("Animations")

            ToggleRow {
                reset: ({ node: GlobalConfig.appearance.anim, setting: "enabled" })
                text: qsTr("Animations")
                subtext: qsTr("Animate the shell's surfaces as they open, move and close")
                checked: GlobalConfig.appearance.anim.enabled
                onToggled: GlobalConfig.appearance.anim.enabled = checked
            }

            SelectRow {
                enabled: GlobalConfig.appearance.anim.enabled
                label: qsTr("Animation preset")
                subtext: qsTr("Motion curves and timing profile")
                fallbackText: Animations.currentName
                fallbackIcon: "animation"
                menuItems: Animations.menuItems
                active: {
                    const items = Animations.menuItems || [];
                    for (let i = 0; i < items.length; i++) {
                        if (items[i].value === Animations.currentPath || items[i].text === Animations.currentName)
                            return items[i];
                    }
                    return items[0] || null;
                }
                onSelected: item => {
                    if (item && item.value !== undefined) {
                        Animations.applyPreset(item.value, item.text);
                    }
                }
            }

            StepperRow {
                reset: ({ node: GlobalConfig.appearance.anim.durations, setting: "scale" })
                enabled: GlobalConfig.appearance.anim.enabled
                label: qsTr("Animation speed")
                subtext: qsTr("Multiplier applied to every animation duration")
                value: GlobalConfig.appearance.anim.durations.scale
                from: 0.25
                to: 4
                stepSize: 0.05
                onMoved: v => GlobalConfig.appearance.anim.durations.scale = v
            }
        }

        SettingsSection {
            title: qsTr("Corners & borders")

            StepperRow {
                reset: ({ node: GlobalConfig.border, setting: "thickness" })
                label: qsTr("Border thickness")
                subtext: qsTr("Pixels. Set to 0 for a borderless look")
                value: GlobalConfig.border.thickness
                from: 0
                to: 50
                stepSize: 1
                onMoved: v => GlobalConfig.border.thickness = v
            }

            StepperRow {
                reset: ({ node: GlobalConfig.border, setting: "roundingTop" })
                label: qsTr("Top border rounding")
                value: GlobalConfig.border.roundingTop
                from: 0
                to: 100
                stepSize: 1
                onMoved: v => GlobalConfig.border.roundingTop = v
            }

            StepperRow {
                reset: ({ node: GlobalConfig.border, setting: "roundingBottom" })
                label: qsTr("Bottom border rounding")
                value: GlobalConfig.border.roundingBottom
                from: 0
                to: 100
                stepSize: 1
                onMoved: v => GlobalConfig.border.roundingBottom = v
            }

            StepperRow {
                reset: ({ node: GlobalConfig.border, setting: "smoothing" })
                label: qsTr("Border smoothing")
                value: GlobalConfig.border.smoothing
                from: 0
                to: 100
                stepSize: 1
                onMoved: v => GlobalConfig.border.smoothing = v
            }

            StepperRow {
                reset: ({ node: GlobalConfig.appearance.rounding, setting: "scale" })
                label: qsTr("Corner radius scale")
                subtext: qsTr("Multiplies the shell and window corner rounding")
                value: GlobalConfig.appearance.rounding.scale
                from: 0.5
                to: 2.0
                stepSize: 0.1
                onMoved: v => GlobalConfig.appearance.rounding.scale = v
            }

            ToggleRow {
                reset: ({ node: GlobalConfig.appearance, setting: "windowRounding" })
                text: qsTr("Rounded window corners")
                subtext: !WindowRounding.available ? qsTr("The rounded corners effect is not installed") : WindowRounding.failed ? qsTr("The rounded corners effect could not be loaded") : qsTr("Round the corners of application windows")
                checked: WindowRounding.available && GlobalConfig.appearance.windowRounding
                enabled: WindowRounding.available
                onToggled: GlobalConfig.appearance.windowRounding = checked
            }

            StepperRow {
                reset: ({ node: GlobalConfig.appearance, setting: "deformScale" })
                label: qsTr("Blur deform")
                value: GlobalConfig.appearance.deformScale
                from: 0
                to: 1.5
                stepSize: 0.05
                onMoved: v => GlobalConfig.appearance.deformScale = v
            }
        }
    }
}
