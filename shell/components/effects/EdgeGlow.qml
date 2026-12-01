import QtQuick
import qs.components
import qs.components.effects
import qs.services

Item {
    id: root

    // How lit the edge is. A drawer raises this while its hover delay runs, so a
    // dwell over the edge reads as intent rather than as the panel being slow.
    property real progress: 0
    // Peak alpha of the light where it meets the edge. Brightness is a setting, so
    // it comes in as a fraction rather than as a colour with an alpha baked in.
    property real glowOpacity: 0.45
    // A vertical edge lights up along its length instead of across it, so the same
    // two gradients are just turned ninety degrees.
    property bool verticalEdge: false
    property color colour: Colours.palette.m3primary

    opacity: root.progress
    // Skipped at rest: an edge-sized shape is not worth painting when the pointer
    // is somewhere else entirely.
    visible: root.opacity > 0

    Rectangle {
        anchors.fill: parent

        // Brightest in the middle of the box and gone by the time it reaches either
        // side, so the light has no seam where the drawer comes out of the edge.
        gradient: Gradient {
            orientation: root.verticalEdge ? Gradient.Horizontal : Gradient.Vertical

            GradientStop {
                position: 0
                color: Qt.alpha(root.colour, 0)
            }
            GradientStop {
                position: 0.5
                color: Qt.alpha(root.colour, root.glowOpacity)
            }
            GradientStop {
                position: 1
                color: Qt.alpha(root.colour, 0)
            }
        }

        // Masked off at the ends of the trigger span, which is what keeps the light
        // reading as a pool over the edge rather than as a stripe across it.
        layer.enabled: true
        layer.effect: Mask {
            maskSource: ends

            Rectangle {
                id: ends

                anchors.fill: parent
                visible: false
                layer.enabled: true

                gradient: Gradient {
                    orientation: root.verticalEdge ? Gradient.Vertical : Gradient.Horizontal

                    GradientStop {
                        position: 0
                        color: "transparent"
                    }
                    GradientStop {
                        position: 0.5
                        color: "white"
                    }
                    GradientStop {
                        position: 1
                        color: "transparent"
                    }
                }
            }
        }
    }
    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}
