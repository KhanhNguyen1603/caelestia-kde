pragma ComponentBehavior: Bound

import "blur"
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Blobs
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import qs.utils
import qs.modules.background
import qs.modules.bar
import qs.modules.dock
import qs.modules.overview as Overview
import qs.modules.bar.components as BarComponents
import qs.modules.background.desktopicons

StyledWindow {
    id: root

    property real blurOffsetTop: 0
    property real blurOffsetBottom: 0
    property real blurOffsetLeft: 0
    property real blurOffsetRight: 0
    property alias overviewAnimConfig: animConfig
    readonly property alias bar: bar
    readonly property alias dockPanel: dockPanel
    readonly property alias interactionWrapper: interactions
    readonly property alias visibilities: visibilities
    readonly property ScreenState screenState: ShellState.forScreen(screen)
    readonly property var monitor: Kwin.monitorFor(screen)
    readonly property bool actualFullscreen: Kwin.hasFullscreenOn(screen?.name ?? "")
    readonly property var desktopMenus: [desktopContextMenu, desktopIconContextMenu, dropMenu]
    readonly property var desktopPopups: [viewOptions, widgetGallery, widgetSettings]
    readonly property bool transientOverlayOpen: panels.popouts.isDetached || panels.popouts.isContextPopout || (panels.popouts.staysOpen && panels.popouts.hasCurrent) || (panels.popouts.hasCurrent && !panels.popouts.isDockPopout) || root.desktopMenus.some(menu => menu.expanded) || root.desktopPopups.some(popup => popup.open) || visibilities.overview || (Visibilities.launcherOpen && Config.launcher.enabled) || (Config.dashboard.enabled && visibilities.dashboard) || (Config.session.enabled && visibilities.session) || (Config.utilities.enabled && visibilities.utilities)
    readonly property bool hasOpenOverlay: focusGrabState.active || transientOverlayOpen || (Config.sidebar.enabled && visibilities.sidebar)
    readonly property bool shellOwnsInput: Boolean(panels.popouts.hasCurrent && root.active)
    readonly property bool hasFullscreen: actualFullscreen && !hasOpenOverlay && !shellOwnsInput
    // The launcher is one panel across outputs: a screen that does not show it
    // still takes input, so that a press there dismisses it.
    readonly property bool foreignLauncherOpen: Visibilities.launcherOpen && !visibilities.launcher
    // A context menu on another screen still needs this layer to take the dismiss
    // click; it must not lift the fullscreen suppression above, which is per screen.
    readonly property bool capturesOverlayInput: hasOpenOverlay || Visibilities.contextPopoutOpen
    // The shell has to paint above a fullscreen window while any overlay, OSD or
    // fullscreen notification is showing, or the fullscreen transition is running.
    readonly property bool drawsOverFullscreen: capturesOverlayInput || panels.osdActive
        || (actualFullscreen && fsTransitionProg < 1)
        || (fsTransitionProg > 0 && Config.general.showOverFullscreen)
        || (panels.notifications.visible && panels.notifications.height > 0 && GlobalConfig.notifs.fullscreen === "on")
        || (((monitor?.lastIpcObject?.specialWorkspace?.name?.length ?? 0) > 0) && (monitor?.activeWorkspace?.toplevels?.values?.some(t => (t?.lastIpcObject?.fullscreen ?? 0) > 1) ?? false))
    // Panels fading out still need the surface mapped until their animations finish.
    readonly property bool visibleOverFullscreen: drawsOverFullscreen || wantsKeyboard
        || panels.notifications.implicitHeight > 0 || panels.toasts.hasToasts

    readonly property bool sidebarPassthrough: visibilities.sidebar && (Visibilities.sidebarPinned || Visibilities.openDialogs > 0)
        && !(transientOverlayOpen || (TrayRegistry.isTrayPopout(panels.popouts.currentName) && (panels.popouts.current as StackView)?.depth > 1))
    property real fsTransitionProg: hasFullscreen ? 1 : 0
    readonly property real sdfBorderOffset: 2 * fsTransitionProg
    // An edge with no thickness still antialiases onto the screen's outermost pixel, which
    // shows as a faint line over maximized windows. Push such an edge just off the screen.
    readonly property real sdfOffsetLeft: Math.max(sdfBorderOffset, 1 - edgeThicknessLeft)
    readonly property real sdfOffsetRight: Math.max(sdfBorderOffset, 1 - edgeThicknessRight)
    readonly property real sdfOffsetTop: Math.max(sdfBorderOffset, 1 - edgeThicknessTop)
    readonly property real sdfOffsetBottom: Math.max(sdfBorderOffset, 1 - edgeThicknessBottom)
    readonly property real overviewBorderThickness: Math.min(root.width, root.height) * 0.15
    property real dynamicBorderThickness: visibilities.overview ? overviewBorderThickness : Config.border.thickness
    property real overviewVerticalOffset: {
        if (!visibilities.overview) return 0;
        const grid = panels && panels.overview ? panels.overview.windowGrid : null;
        return grid ? grid.verticalOffset : 0;
    }
    readonly property real borderThickness: dynamicBorderThickness * (1 - fsTransitionProg)
    readonly property real borderRoundingTop: Config.border.roundingTop * (1 - fsTransitionProg)
    readonly property real borderRoundingBottom: Config.border.roundingBottom * (1 - fsTransitionProg)
    readonly property real borderRounding: Math.max(borderRoundingTop, borderRoundingBottom)
    readonly property real shadowOpacity: 0.7 * (1 - fsTransitionProg)
    readonly property real borderLayoutThickness: hasFullscreen ? 0 : dynamicBorderThickness
    readonly property real edgeThicknessLeft: Math.max(bar.position === "left" ? bar.implicitWidth : 0, root.borderThickness)
    readonly property real edgeThicknessRight: Math.max(bar.position === "right" ? bar.implicitWidth : 0, root.borderThickness)
    readonly property real edgeThicknessTop: Math.max(bar.position === "top" ? bar.implicitHeight : 0, root.borderThickness)
    readonly property real edgeThicknessBottom: Math.max(bar.position === "bottom" ? bar.implicitHeight : 0, root.borderThickness)
    property color surfaceColour: Colours.tPalette.m3surface
    readonly property int dragMaskPadding: {
        if (focusGrabState.active || panels.popouts.isDetached)
            return 0;
        if (!monitor)
            return 0;

        const wsId = Kwin.activeWorkspaceFor(monitor.name);
        if (Kwin.filterWindows(Kwin.windowList, wsId, monitor.name, false).length > 0)
            return 0;

        const thresholds = [];
        for (const panel of ["dashboard", "launcher", "session", "sidebar"])
            if (Config[panel].enabled)
                thresholds.push(Config[panel].dragThreshold);
        return Math.max(...thresholds);
    }

    readonly property bool wantsKeyboard: panels.wantsKeyboard || widgetSettings.open

    function commitLayerSurface(): void {
        if (root.actualFullscreen && root.visible)
            LayerSurface.commit(root.contentItem);
    }

    function queueLayerSurfaceCommit(): void {
        if (root.actualFullscreen && root.visible)
            Qt.callLater(root.commitLayerSurface);
    }

    onHasFullscreenChanged: {
        if (!hasFullscreen)
            return;
        visibilities.launcher = false;
        visibilities.session = false;
        visibilities.dashboard = false;
        panels.popouts.close();
    }

    name: "drawers"

    WlrLayershell.namespace: "dock"
    mask: {
        if (capturesOverlayInput && !sidebarPassthrough) return fullRegion;
        if (hasFullscreen) return emptyRegion;
        return regions;
    }
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: !wantsKeyboard && drawsOverFullscreen ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: wantsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Let the keyboard and input mask bindings settle on both open and close.
    onWantsKeyboardChanged: root.queueLayerSurfaceCommit()
    onMaskChanged: root.queueLayerSurfaceCommit()

    onActualFullscreenChanged: {
        if (actualFullscreen) {
            if (visibilities.sidebar && Visibilities.sidebarPinned) {
                visibilities.sidebarSuspended = true;
                visibilities.sidebar = false;
            }
        } else if (visibilities.sidebarSuspended) {
            visibilities.sidebarSuspended = false;
            if (Visibilities.sidebarPinned)
                visibilities.sidebar = true;
        }
    }

    // Attaching the native window updates screen and focus synchronously.
    // Wait for those bindings to settle before mapping or unmapping it.
    Binding on visible {
        delayed: true
        value: !root.hasFullscreen || root.visibleOverFullscreen || !GameMode.releaseGraphicsOn(root.screen?.name ?? "")
    }

    Connections {
        function onActiveWindowChanged(): void {
            if (Kwin.activeWindow?.fullscreen && panels.popouts.hasCurrent && !panels.popouts.isDockPopout) {
                Qt.callLater(() => {
                    if (!root.active && Kwin.activeWindow?.fullscreen && panels.popouts.hasCurrent && !panels.popouts.isDockPopout)
                        panels.popouts.close();
                });
            }
        }

        target: Kwin
    }
    FocusReturn {
        active: root.wantsKeyboard
    }
    Connections {
        function onLauncherChanged(): void {
            if (root.visibilities.launcher)
                Visibilities.closeTransients("launcher");
        }

        function onDashboardChanged(): void {
            if (root.visibilities.dashboard)
                Visibilities.closeTransients("dashboard");
        }

        function onUtilitiesChanged(): void {
            if (root.visibilities.utilities)
                Visibilities.closeTransients("utilities");
        }

        function onSessionChanged(): void {
            if (root.visibilities.session)
                Visibilities.closeTransients("session");
        }

        function onOverviewChanged(): void {
            if (root.visibilities.overview)
                Visibilities.closeTransients("overview");
        }

        target: root.visibilities
    }

    Overview.Anim {
        id: animConfig
    }
    Behavior on dynamicBorderThickness { NumberAnimation { duration: animConfig.blobDuration; easing.type: animConfig.easingType } }
    Behavior on overviewVerticalOffset { NumberAnimation { duration: animConfig.blobDuration; easing.type: animConfig.easingType } }
    Behavior on fsTransitionProg {
        Anim {}
    }
    Behavior on surfaceColour {
        CAnim {}
    }
    Region {
        id: emptyRegion

        x: panels.notifications.x + panels.leftMargin
        y: panels.notifications.y + panels.topMargin
        width: panels.notifications.width
        height: panels.notifications.height

        Region {
            x: root.width - width
            y: panels.osdWrapper.y + panels.topMargin
            width: panels.osdWrapper.width * (1 - panels.osd.offsetScale) + panels.topMargin
            height: panels.osd.height
        }
    }
    Regions {
        id: regions

        bar: bar
        dockPanel: dockPanel
        panels: panels
        win: root
    }
    Region {
        id: fullRegion

        x: 0
        y: 0
        width: root.width
        height: root.height
    }
    QtObject {
        id: focusGrabState

        property bool active: (visibilities.launcher && Config.launcher.enabled) || (visibilities.session && Config.session.enabled) || (visibilities.sidebar && Config.sidebar.enabled) || (!Config.dashboard.showOnHover && visibilities.dashboard && Config.dashboard.enabled) || (!Config.utilities.showOnHover && visibilities.utilities && Config.utilities.enabled) || (TrayRegistry.isTrayPopout(panels.popouts.currentName) && (panels.popouts.current as StackView)?.depth > 1)

        function clear(forceSidebar = false) {
            visibilities.launcher = false;
            visibilities.session = false;

            if (forceSidebar)
                GlobalConfig.sidebar.pinned = false;
            if (forceSidebar || !Visibilities.sidebarPinned)
                visibilities.sidebar = false;
            visibilities.dashboard = false;
            visibilities.utilities = false;
            Visibilities.setOverview(false);
            Visibilities.closeContextPopouts();
            panels.popouts.close();
            bar.closeTray();
        }

        onActiveChanged: {
        }
    }
    StyledRect {
        property bool _wasActive: false

        anchors.fill: parent
        opacity: (visibilities.session && Config.session.enabled) || panels.popouts.detachedMode !== "" ? 0.5 : 0
        color: Colours.palette.m3scrim

        Timer {
            id: kdeFocusGrab

            interval: 100
            repeat: true
            running: focusGrabState.active || panels.popouts.isDetached
            onRunningChanged: {
                if (!running) {
                    parent._wasActive = false;
                }
            }
            onTriggered: {
                if (Visibilities.openDialogs > 0) {
                    parent._wasActive = false;
                    return;
                }

                let anyActive = root.active || root.activeFocusItem !== null;

                if (anyActive) {
                    parent._wasActive = true;
                } else if (parent._wasActive && !anyActive) {
                    parent._wasActive = false;
                    focusGrabState.clear();
                    if (panels.popouts.isDetached) panels.popouts.close();
                }
            }
        }
        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }
    Item {
        id: overviewWallpaperLayer

        anchors.fill: parent
        visible: wallpaperLoader.active
        layer.enabled: visible && GlobalConfig.overview.disableWallpaperBlur && opacity > 0 && opacity < 1
        opacity: visibilities.overview && wallpaperLoader.item?.ready ? 1 : 0

        Behavior on opacity { NumberAnimation { duration: animConfig.wallpaperDuration; easing.type: animConfig.easingType } }

        // The mask and blur retain screen-sized textures while hidden.
        // Destroy them with the image once the close animation finishes.
        Loader {
            id: wallpaperLoader

            anchors.fill: parent
            asynchronous: true
            active: visibilities.overview || overviewWallpaperLayer.opacity > 0
            sourceComponent: Item {
                readonly property bool ready: wallpaperImage.status === Image.Ready

                Item {
                    id: scaledWallpaperContainer

                    anchors.fill: parent

                    Image {
                        id: wallpaperImage

                        readonly property string rawSource: {
                            const cur = (Config.background.perScreenWallpapers && root.screen ? Wallpapers.screenPaths[root.screen.name] : "") || Wallpapers.current;
                            if (Images.isVideo(cur)) {
                                const hifi = Wallpapers.thumbHifi(cur);
                                return hifi !== "" ? hifi : Wallpapers.getThumbnailHifiPath(cur);
                            }
                            return cur;
                        }

                        anchors.fill: parent
                        scale: 1.0 + (root.dynamicBorderThickness / Math.max(1, root.overviewBorderThickness)) * 0.1
                        asynchronous: true
                        cache: false
                        fillMode: root.fillMode !== undefined ? root.fillMode : Image.PreserveAspectCrop
                        source: rawSource ? (rawSource.startsWith("file://") ? rawSource : `file://${rawSource}`) : ""
                        sourceSize: {
                            const dpr = root.screen?.devicePixelRatio ?? 1;
                            return Qt.size(Math.max(1, Math.round(root.width * dpr)), Math.max(1, Math.round(root.height * dpr)));
                        }
                    }
                }
                Item {
                    id: maskContainer

                    anchors.fill: parent

                    BlobGroup {
                        id: overviewBlurMask

                        color: "white"
                    }
                    BlobInvertedRect {
                        anchors.fill: parent
                        anchors.margins: -50
                        group: overviewBlurMask
                        radiusTop: root.borderRoundingTop
                        radiusBottom: root.borderRoundingBottom
                        borderLeft: root.edgeThicknessLeft - anchors.margins - root.sdfOffsetLeft
                        borderRight: root.edgeThicknessRight - anchors.margins - root.sdfOffsetRight
                        borderTop: root.edgeThicknessTop - root.overviewVerticalOffset - anchors.margins - root.sdfOffsetTop
                        borderBottom: root.edgeThicknessBottom + root.overviewVerticalOffset - anchors.margins - root.sdfOffsetBottom
                        Config.screen: root.screen.name
                    }
                }
                ShaderEffectSource {
                    id: overviewWallpaperSource

                    sourceItem: scaledWallpaperContainer
                    anchors.fill: parent
                    hideSource: !GlobalConfig.overview.disableWallpaperBlur
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: overviewWallpaperSource
                    autoPaddingEnabled: false
                    maskEnabled: GlobalConfig.overview.disableWallpaperBlur
                    maskSource: ShaderEffectSource {
                        sourceItem: maskContainer
                        hideSource: true
                    }
                    blurEnabled: GlobalConfig.appearance.blur && (GlobalConfig.overview.enableOverviewBlur || !GlobalConfig.overview.disableWallpaperBlur)
                    blurMax: GlobalConfig.overview.blurMax
                    blur: 1.0
                }
            }
        }
    }
    Item {
        id: layoutContainer

        anchors.fill: parent
        opacity: GlobalConfig.appearance.pitchBlack ? 1 : (Colours.transparency.enabled ? Colours.transparency.base : 1.0)
        layer.enabled: root.shadowOpacity > 0.01
        layer.effect: MultiEffect {
            shadowEnabled: true
            blurMax: 15
            shadowColor: Qt.alpha(Colours.palette.m3shadow, Math.max(0, root.shadowOpacity))
        }

        BlobGroup {
            id: blobGroup

            color: GlobalConfig.appearance.pitchBlack ? "#000000" : root.surfaceColour
            smoothing: Config.border.smoothing
        }
        BlobInvertedRect {
            anchors.fill: parent
            anchors.margins: -50
            group: bar.isIsland ? null : blobGroup
            visible: !bar.isIsland
            radiusTop: root.borderRoundingTop
            radiusBottom: root.borderRoundingBottom
            borderLeft: root.edgeThicknessLeft - anchors.margins - root.sdfOffsetLeft
            borderRight: root.edgeThicknessRight - anchors.margins - root.sdfOffsetRight
            borderTop: root.edgeThicknessTop - root.overviewVerticalOffset - anchors.margins - root.sdfOffsetTop
            borderBottom: root.edgeThicknessBottom + root.overviewVerticalOffset - anchors.margins - root.sdfOffsetBottom
            Config.screen: root.screen.name
        }
        BlobRect {
            id: islandBarBg

            visible: bar.isIsland && !visibilities.overview
            group: (bar.isIsland && !visibilities.overview) ? blobGroup : null
            x: bar.x
            y: bar.y
            implicitWidth: bar.width
            implicitHeight: bar.height
            radius: Tokens.rounding.extraLarge
            deformScale: (GlobalConfig.appearance.blurMask || !GlobalConfig.appearance.transparency.enabled) ? ((0.1 * Config.appearance.deformScale) / 10000) : 0
        }
        BlobRect {
            visible: dockPanel.visible && !visibilities.overview
            group: (!visibilities.overview && dockPanel.visible) ? blobGroup : null
            x: dockPanel.x
            y: dockPanel.y
            implicitWidth: dockPanel.width
            implicitHeight: dockPanel.height
            radius: Tokens.rounding.extraLarge
            deformScale: (GlobalConfig.appearance.blurMask || !GlobalConfig.appearance.transparency.enabled) ? ((0.1 * Config.appearance.deformScale) / 10000) : 0
        }
        PanelBg {
            id: dashBg

            panel: panels.dashboard
            deformAmount: 0.1
            y: panel.y + panels.topMargin - (panels.dashboard.hasEdgePanelTop ? 5 * panels.dashboard.offsetScale : 0)
        }
        PanelBg {
            id: launcherBg

            panel: panels.launcher
            deformAmount: 0.1
            y: panel.y + panels.topMargin + (panels.launcher.vAnchor === "top" ? -5 : (panels.launcher.vAnchor === "bottom" ? 5 : 0)) * panels.launcher.offsetScale
        }
        PanelBg {
            id: sessionBg

            panel: panels.sessionWrapper
            deformAmount: 0.2
            x: panels.sessionWrapper.x + panels.leftMargin
            implicitWidth: panels.sessionWrapper.width
        }
        PanelBg {
            id: sidebarBg

            property bool connectedToPopout: (bar.position === "top" || bar.position === "bottom") && panels.popoutsWrapper.activePanel === bar && panels.popouts.sidebarOpen && panels.popouts.implicitWidth <= Visibilities.sidebarWidthFor(Tokens.sizes.sidebar.width) + 1 && !panels.popouts.isDockPopout

            panel: panels.sidebar
            deformAmount: Visibilities.sidebarResizing ? 0 : 0.03
            implicitHeight: panel.height * (1 / rawDeformMatrix.m22) + 2
            exclude: {
                let arr = [];
                if (panels.sidebar.offsetScale <= 0.08) arr.push(utilsBg);
                if (connectedToPopout) arr.push(popoutBg);
                return arr;
            }
            topLeftRadius: bar.isIsland ? radius : ((bar.position === "top" && connectedToPopout) ? 0 : (bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius))
            topRightRadius: bar.isIsland ? radius : ((bar.position === "top" && connectedToPopout) ? 0 : (bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius))
            bottomLeftRadius: bar.isIsland ? radius : ((bar.position === "bottom" && connectedToPopout) ? 0 : (bar.position === "right" ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius))
            bottomRightRadius: bar.isIsland ? radius : ((bar.position === "bottom" && connectedToPopout) ? 0 : (bar.position === "right" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius))
        }
        PanelBg {
            id: osdBg

            panel: panels.osdWrapper
            deformAmount: 0.25
            x: panels.osdWrapper.x + panels.leftMargin
            implicitWidth: panels.osdWrapper.width
        }
        PanelBg {
            id: notifsBg

            panel: panels.notifications
            exclude: [utilsBg, popoutBg]
        }
        PanelBg {
            id: utilsBg

            panel: panels.utilities
            deformAmount: panels.sidebar.visible ? 0.1 : 0.15
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [sidebarBg]
            topLeftRadius: bar.isIsland ? radius : (bar.position === "right" ? radius : (bar.position === "bottom" ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius))
            topRightRadius: bar.isIsland ? radius : (bar.position === "right" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : (bar.position === "bottom" ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius))
            bottomLeftRadius: bar.isIsland ? radius : (bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius)
            bottomRightRadius: bar.isIsland ? radius : (bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius)
        }
        PanelBg {
            id: contextMenuBg

            // Squared off while the panel beside it shares one of its edges, so that
            // the two meet on a single straight line instead of leaving a notch.
            readonly property bool attachedTop: contextSubmenuBg.attachedTop
            readonly property bool attachedBottom: contextSubmenuBg.attachedBottom

            panel: desktopContextMenu.backgroundItem
            visible: desktopContextMenu.visible && panel.width > 0
            x: panel.x
            y: panel.y
            // Held out of the fusion: blended together, the edges the two panels share
            // swell where they meet, which reads as a bump on an otherwise straight line.
            exclude: contextSubmenuBg.seamed ? [contextSubmenuBg] : []
            topRightRadius: attachedTop && contextSubmenuBg.opensRight ? 0 : radius
            topLeftRadius: attachedTop && !contextSubmenuBg.opensRight ? 0 : radius
            bottomRightRadius: attachedBottom && contextSubmenuBg.opensRight ? 0 : radius
            bottomLeftRadius: attachedBottom && !contextSubmenuBg.opensRight ? 0 : radius
        }
        PanelBg {
            id: contextSubmenuBg

            // qmllint disable missing-property
            readonly property bool attachedTop: seamed && desktopContextMenu.submenuPanel.flushTop
            readonly property bool attachedBottom: seamed && desktopContextMenu.submenuPanel.flushBottom
            readonly property bool opensRight: !seamed || desktopContextMenu.submenuPanel.opensRight
            // qmllint enable missing-property
            // Stays on while the panel is still on screen, its closing animation
            // included: the corners flipping back mid-animation would show the two
            // fused again, with the bump that comes with it.
            readonly property bool seamed: desktopContextMenu.submenuOpen || desktopContextMenu.submenuPanel.hScale > 0

            panel: desktopContextMenu.submenuPanel
            visible: desktopContextMenu.visible && panel.width > 0
            x: panel.x
            y: panel.y
            exclude: seamed ? [contextMenuBg] : []
            excludeCorners: seamed ? [contextMenuBg] : []
            topLeftRadius: opensRight ? 0 : radius
            bottomLeftRadius: opensRight ? 0 : radius
            topRightRadius: opensRight ? radius : 0
            bottomRightRadius: opensRight ? radius : 0
        }
        PanelBg {
            id: popoutBg

            readonly property var activePanel: panels.popoutsWrapper.activePanel
            readonly property bool ownsSurface: panels.popouts.currentOwnsSurface
            readonly property bool isFloatingTray: panels.popouts.currentName === "trayOverflow"
            readonly property real trayMargin: isFloatingTray ? (panels.popouts.currentMargin * (panels.popouts.current?.scaleOffset ?? 1)) : 0
            readonly property real trayHInset: isFloatingTray ? (panels.popoutsWrapper.isHorizontal ? trayMargin : trayMargin * (1 - panels.popoutsWrapper.offsetScale)) : 0
            readonly property real trayVInset: isFloatingTray ? (panels.popoutsWrapper.isHorizontal ? trayMargin * (1 - panels.popoutsWrapper.offsetScale) : trayMargin) : 0
            property real extraShift: (panels.popouts.isDetached || activePanel.isIsland) ? 0 : 0.2
            property bool connectedToSidebar: activePanel === bar && (activePanel.position === "top" || activePanel.position === "bottom") && panels.popouts.sidebarOpen && panels.popouts.implicitWidth <= Visibilities.sidebarWidthFor(Tokens.sizes.sidebar.width) + 1 && !panels.popouts.isDockPopout

            readonly property bool shown: panel.visible && !popoutBg.ownsSurface
            readonly property real closeTuck: (panels.popouts.isDetached ? 0 : ((activePanel === dockPanel || activePanel.isIsland) ? Config.border.smoothing + 10 : Config.border.smoothing / 4)) * panels.popoutsWrapper.offsetScale

            visible: popoutBg.shown
            group: popoutBg.shown ? blobGroup : null

            panel: panels.popoutsWrapper
            deformAmount: connectedToSidebar ? 0.03 : (panels.popouts.isDetached ? 0.05 : 0.1)
            exclude: connectedToSidebar ? [sidebarBg] : (isFloatingTray && bar.isIsland && panels.popoutsWrapper.offsetScale <= 0.08 ? [islandBarBg] : [])
            x: {
                const shift = activePanel.isIsland ? 0 : (isFloatingTray ? extraShift * panels.popoutsWrapper.offsetScale : extraShift);
                const baseX = panels.popoutsWrapper.x + panels.leftMargin + trayHInset;
                const tuck = popoutBg.closeTuck;
                if (activePanel.position === "left")
                    return baseX - panels.popoutsWrapper.width * shift - tuck;
                if (activePanel.position === "right")
                    return baseX + tuck;
                return baseX;
            }
            implicitWidth: {
                const shift = activePanel.isIsland ? 0 : (isFloatingTray ? extraShift * panels.popoutsWrapper.offsetScale : extraShift);
                const baseW = Math.max(0, panels.popoutsWrapper.width - trayHInset * 2);
                if (activePanel.position === "left" || activePanel.position === "right")
                    return baseW * (1 + shift);
                return baseW;
            }
            bottomLeftRadius: activePanel.isIsland ? radius : ((activePanel.position === "top" && connectedToSidebar) ? 0 : radius)
            bottomRightRadius: activePanel.isIsland ? radius : ((activePanel.position === "top" && connectedToSidebar) ? 0 : radius)
            topLeftRadius: activePanel.isIsland ? radius : ((activePanel.position === "bottom" && connectedToSidebar) ? 0 : radius)
            topRightRadius: activePanel.isIsland ? radius : ((activePanel.position === "bottom" && connectedToSidebar) ? 0 : radius)
            y: {
                const shift = activePanel.isIsland ? 0 : (isFloatingTray ? extraShift * panels.popoutsWrapper.offsetScale : extraShift);
                const baseY = panels.popoutsWrapper.y + panels.topMargin + trayVInset;
                const tuck = popoutBg.closeTuck;
                if (activePanel.position === "top")
                    return baseY - panels.popoutsWrapper.height * shift - tuck;
                if (activePanel.position === "bottom")
                    return (connectedToSidebar ? baseY - Tokens.spacing.extraLarge - 10 : baseY) + tuck;
                return baseY;
            }
            implicitHeight: {
                const shift = activePanel.isIsland ? 0 : (isFloatingTray ? extraShift * panels.popoutsWrapper.offsetScale : extraShift);
                const baseH = Math.max(0, panels.popoutsWrapper.height - trayVInset * 2);
                if (activePanel.position === "top" || activePanel.position === "bottom") {
                    let h = baseH * (1 + shift);
                    if (connectedToSidebar) h += Tokens.spacing.extraLarge + 10;
                    return h;
                }
                return baseH;
            }

            Behavior on extraShift {
                Anim {
                    type: Anim.DefaultSpatial
                }
            }
        }
    }
    DrawerVisibilities {
        id: visibilities

        onOverviewChanged: {
            if (overview && !GlobalConfig.overview.enabled) {
                overview = false;
            }
        }
        Component.onCompleted: Visibilities.load(root.screen, this)
        Component.onDestruction: Visibilities.unload(this)
    }
    Interactions {
        id: interactions

        screen: root.screen
        popouts: panels.popouts
        visibilities: visibilities
        dismissLauncher: root.foreignLauncherOpen
        panels: panels
        bar: bar
        dockPanel: dockPanel
        borderThickness: root.borderLayoutThickness
        fullscreen: root.hasFullscreen
        capturesDismissClick: root.capturesOverlayInput
        focusGrab: focusGrabState
        states: [
            State {
                name: "left"
                when: bar.position === "left"

                AnchorChanges {
                    target: bar
                    anchors.left: parent.left
                    anchors.right: undefined
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                }
                PropertyChanges {
                    target: bar
                    width: bar.implicitWidth
                    height: undefined
                    anchors.topMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.bottomMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.leftMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.rightMargin: 0
                }
            },
            State {
                name: "right"
                when: bar.position === "right"

                AnchorChanges {
                    target: bar
                    anchors.left: undefined
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                }
                PropertyChanges {
                    target: bar
                    width: bar.implicitWidth
                    height: undefined
                    anchors.topMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.bottomMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.leftMargin: 0
                    anchors.rightMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                }
            },
            State {
                name: "top"
                when: bar.position === "top"

                AnchorChanges {
                    target: bar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: undefined
                }
                PropertyChanges {
                    target: bar
                    width: undefined
                    height: bar.implicitHeight
                    anchors.leftMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.rightMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.topMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.bottomMargin: 0
                }
            },
            State {
                name: "bottom"
                when: bar.position === "bottom"

                AnchorChanges {
                    target: bar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: undefined
                    anchors.bottom: parent.bottom
                }
                PropertyChanges {
                    target: bar
                    width: undefined
                    height: bar.implicitHeight
                    anchors.leftMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.rightMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.bottomMargin: bar.isIsland ? Tokens.spacing.extraLarge : 0
                    anchors.topMargin: 0
                }
            }
        ]

        MouseArea {
            anchors.fill: parent
            visible: visibilities.overview
            onClicked: Visibilities.setOverview(false)
        }
        // The edge lights up where a drawer will come from while its hover delay runs,
        // so the wait reads as intent rather than as the panel being slow. Spread over
        // the same span the pointer test uses, and drawn under the panels: the light
        // belongs to the screen behind the drawer.
        EdgeGlow {
            readonly property point span: interactions.panelWidthSpan(panels.dashboard, Config.dashboard.hoverWidth)

            x: (span.x + span.y) / 2 - width / 2
            // Centred on the screen edge itself, so only the inner half of the light
            // is on screen and it fades out instead of stopping at a line.
            y: -height / 2
            width: span.y - span.x
            height: interactions.glowDepth(Config.dashboard.glowBrightness) * 2
            glowOpacity: Config.dashboard.glowBrightness / 100
            progress: interactions.dashboardHoverPending ? 1 : 0
        }
        EdgeGlow {
            readonly property point span: interactions.panelWidthSpan(panels.utilities, Config.utilities.hoverWidth)
            // The quick toggle hangs off the top when the bar already owns the bottom.
            readonly property real edgeY: bar.position === "bottom" ? 0 : root.height

            x: (span.x + span.y) / 2 - width / 2
            y: edgeY - height / 2
            width: span.y - span.x
            height: interactions.glowDepth(Config.utilities.glowBrightness) * 2
            glowOpacity: Config.utilities.glowBrightness / 100
            progress: interactions.utilitiesHoverPending ? 1 : 0
        }
        EdgeGlow {
            readonly property point span: interactions.panelHeightSpan(panels.osdWrapper, Config.osd.hoverWidth)
            // The OSD crosses to the left edge when the bar sits on the right.
            readonly property real edgeX: bar.position === "right" ? 0 : root.width

            x: edgeX - width / 2
            y: (span.x + span.y) / 2 - height / 2
            width: interactions.glowDepth(Config.osd.glowBrightness) * 2
            height: span.y - span.x
            verticalEdge: true
            glowOpacity: Config.osd.glowBrightness / 100
            progress: interactions.osdHoverPending ? 1 : 0
        }
        Panels {
            id: panels

            screen: root.screen
            screenState: root.screenState
            visibilities: visibilities
            bar: bar
            dockPanel: dockPanel
            borderThickness: root.borderThickness
            overviewBorderThickness: root.overviewBorderThickness
            overviewAnimConfig: root.overviewAnimConfig
            utilities.horizontalStretch: (sidebarBg.rawDeformMatrix.m11 - 1) / 2 + 1
            utilities.deformMatrix: utilsBg.rawDeformMatrix
            dashboard.transform: Matrix4x4 {
                matrix: dashBg.deformMatrix
            }
            launcher.transform: Matrix4x4 {
                matrix: launcherBg.deformMatrix
            }
            session.transform: Matrix4x4 {
                matrix: sessionBg.deformMatrix
            }
            sidebar.transform: Matrix4x4 {
                matrix: sidebarBg.deformMatrix
            }
            osd.transform: Matrix4x4 {
                matrix: osdBg.deformMatrix
            }
            notifications.transform: Matrix4x4 {
                matrix: notifsBg.deformMatrix
            }
            utilities.transform: Matrix4x4 {
                matrix: utilsBg.deformMatrix
            }
            popouts.transform: Matrix4x4 {
                matrix: popoutBg.deformMatrix
            }
            cursorPos: Qt.point(interactions.mouseX, interactions.mouseY)
        }
        BarWrapper {
            id: bar

            property string vAnchor: (bar.position === "left" || bar.position === "right") ? "both" : (bar.position === "top" ? "top" : "bottom")
            property string hAnchor: (bar.position === "top" || bar.position === "bottom") ? "both" : (bar.position === "left" ? "left" : "right")

            screen: root.screen
            visibilities: visibilities
            popouts: panels.popouts
            fullscreen: root.hasFullscreen
            Component.onCompleted: Visibilities.registerBar(root.screen, this)
        }
        DockWrapper {
            id: dockPanel

            property string vAnchor: (dockPanel.position === "left" || dockPanel.position === "right") ? "none" : (dockPanel.position === "top" ? "top" : "bottom")
            property string hAnchor: (dockPanel.position === "top" || dockPanel.position === "bottom") ? "none" : (dockPanel.position === "left" ? "left" : "right")

            x: {
                if (dockPanel.position === "left") {
                    return (bar.position === "left" ? bar.implicitWidth + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0);
                } else if (dockPanel.position === "right") {
                    return parent.width - width - ((bar.position === "right" ? bar.implicitWidth + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0));
                } else {
                    if (Config.dockPanel.alignment === "start") {
                        return (bar.position === "left" ? bar.implicitWidth + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0);
                    } else if (Config.dockPanel.alignment === "end") {
                        return parent.width - width - ((bar.position === "right" ? bar.implicitWidth + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0));
                    } else {
                        return Math.round((parent.width - width) / 2);
                    }
                }
            }

            y: {
                if (dockPanel.position === "top") {
                    return (bar.position === "top" ? bar.implicitHeight + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0);
                } else if (dockPanel.position === "bottom") {
                    return parent.height - height - ((bar.position === "bottom" ? bar.implicitHeight + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0));
                } else {
                    if (Config.dockPanel.alignment === "start") {
                        return (bar.position === "top" ? bar.implicitHeight + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0);
                    } else if (Config.dockPanel.alignment === "end") {
                        return parent.height - height - ((bar.position === "bottom" ? bar.implicitHeight + (bar.isIsland ? Tokens.spacing.extraLarge : 0) : 0) + (dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0));
                    } else {
                        return Math.round((parent.height - height) / 2);
                    }
                }
            }

            screen: root.screen
            visibilities: visibilities
            popouts: panels.popouts
            fullscreen: root.hasFullscreen
            Component.onCompleted: Visibilities.registerDockPanel(root.screen, this)
            Component.onDestruction: Visibilities.unregisterDockPanel(root.screen)
        }
        Connections {
            function onOpenDesktopContextMenu(x, y, screenName) {
                if (ContextMenuStore.editMode || Config.background.disableQuickshellDesktop)
                    return;
                if (root.screen.name === screenName) {
                    desktopContextMenuAnchor.x = x;
                    desktopContextMenuAnchor.y = y;
                    if (desktopContextMenu.expanded)
                        desktopContextMenu.reopen();
                    else
                        desktopContextMenu.expanded = true;
                }
            }

            target: ContextMenuStore
        }
        Connections {
            function onOpenIconContextMenu(screenName: string, x: real, y: real, keys: var, inGroup: string): void {
                if (root.screen.name === screenName) {
                    desktopIconContextMenu.openAt(x, y, keys, inGroup);
                }
            }

            function onOpenDropMenu(screenName: string, x: real, y: real, urls: var, target: string, cell: var): void {
                if (root.screen.name === screenName) {
                    dropMenu.openAt(x, y, urls, target, cell);
                }
            }

            function onViewOptionsRequested(screenName: string, x: real, y: real): void {
                if (root.screen.name === screenName) {
                    viewOptions.openAt(x, y);
                }
            }

            function onAddWidgetRequested(screenName: string, x: real, y: real): void {
                if (root.screen.name === screenName) {
                    const ctrl = DesktopLayout.controllerFor(screenName);
                    widgetGallery.openAt(x, y, ctrl ? ctrl.cellAt(x, y) : null);
                }
            }

            function onWidgetSettingsRequested(screenName: string, rect: var, id: string): void {
                if (root.screen.name === screenName)
                    widgetSettings.openAt(rect, id);
            }

            target: DesktopLayout
        }
        Item {
            id: desktopContextMenuAnchor
        }
        DesktopContextMenu {
            id: desktopContextMenu

            attachTo: desktopContextMenuAnchor
            screenName: root.screen.name
            z: 9999
        }
        DesktopIconContextMenu {
            id: desktopIconContextMenu

            controller: DesktopLayout.controllerFor(root.screen.name)
            z: 9999
        }
        DropMenu {
            id: dropMenu

            controller: DesktopLayout.controllerFor(root.screen.name)
            z: 9999
        }
        ViewOptions {
            id: viewOptions

            controller: DesktopLayout.controllerFor(root.screen.name)
            screenName: root.screen.name
            z: 10000
        }
        WidgetGallery {
            id: widgetGallery

            controller: DesktopLayout.controllerFor(root.screen.name)
            z: 10000
        }
        WidgetSettings {
            id: widgetSettings

            controller: DesktopLayout.controllerFor(root.screen.name)
            z: 10000
        }
    }

    Config.screen: screen.name
    BackgroundEffect.blurRegion: Region {
        Region { x: -10; y: -10; width: 1; height: 1 }
        Region {
            x: root.edgeThicknessLeft
            y: root.edgeThicknessTop
            width: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingTop : 0
            height: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingTop : 0
            intersection: Intersection.Combine
        }
        Region {
            x: root.width - root.edgeThicknessRight - root.borderRoundingTop
            y: root.edgeThicknessTop
            width: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingTop : 0
            height: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingTop : 0
            intersection: Intersection.Combine
        }
        Region {
            x: root.edgeThicknessLeft
            y: root.height - root.edgeThicknessBottom - root.borderRoundingBottom
            width: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingBottom : 0
            height: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingBottom : 0
            intersection: Intersection.Combine
        }
        Region {
            x: root.width - root.edgeThicknessRight - root.borderRoundingBottom
            y: root.height - root.edgeThicknessBottom - root.borderRoundingBottom
            width: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingBottom : 0
            height: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur && GlobalConfig.appearance.blurMask) ? root.borderRoundingBottom : 0
            intersection: Intersection.Combine
        }
        // Cut 2px into the border at each corner so the arc's anti-aliased edge
        // blends against the unblurred backdrop instead of tracing the blur
        // region's whole-pixel steps. The bands follow so the cut cannot notch them.
        RoundedRegion {
            intersection: Intersection.Subtract
            active: GlobalConfig.appearance.blurMask
            inLeft: root.edgeThicknessLeft + root.borderRounding
            inRight: root.width - root.edgeThicknessRight - root.borderRounding
            inTop: root.edgeThicknessTop + root.borderRoundingTop
            inBottom: root.height - root.edgeThicknessBottom - root.borderRoundingBottom
            rTop: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible) ? root.borderRoundingTop + 2 : 0
            rBottom: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible) ? root.borderRoundingBottom + 2 : 0
            rLeft: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible) ? root.borderRounding + 2 : 0
            rRight: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible) ? root.borderRounding + 2 : 0
        }
        Region {
            x: 0; y: 0
            width: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur) ? root.edgeThicknessLeft : 0
            height: root.height
            intersection: Intersection.Combine
        }
        Region {
            x: root.width - root.edgeThicknessRight; y: 0
            width: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur) ? root.edgeThicknessRight : 0
            height: root.height
            intersection: Intersection.Combine
        }
        Region {
            x: 0; y: 0
            width: root.width
            height: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur) ? root.edgeThicknessTop : 0
            intersection: Intersection.Combine
        }
        Region {
            x: 0; y: root.height - root.edgeThicknessBottom
            width: root.width
            height: (!bar.isIsland && !visibilities.overview && !overviewWallpaperLayer.visible && GlobalConfig.appearance.blur) ? root.edgeThicknessBottom : 0
            intersection: Intersection.Combine
        }
        BlurMask {
            target: bar
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: bar.vAnchor
            hAnchor: bar.hAnchor
        }
        BlurMask {
            target: dockPanel
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: dockPanel.vAnchor
            hAnchor: dockPanel.hAnchor
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
        }
        BlurMask {
            target: panels.sidebar
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: panels.sidebar.vAnchor
            hAnchor: panels.sidebar.hAnchor
            offsetScale: panels.sidebar.offsetScale
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
            deformMatrix: sidebarBg.deformMatrix
        }
        BlurMask {
            target: panels.notifications
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: panels.notifications.popoutInset > 0 ? "none" : panels.notifications.vAnchor
            hAnchor: panels.notifications.hAnchor
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
            deformMatrix: notifsBg.deformMatrix
        }
        BlurMask {
            target: panels.osdWrapper
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: panels.osdWrapper.vAnchor
            hAnchor: panels.osdWrapper.hAnchor
            offsetScale: panels.osd.offsetScale
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
            deformMatrix: osdBg.deformMatrix
        }
        BlurMask {
            target: panels.sessionWrapper
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: panels.sessionWrapper.vAnchor
            hAnchor: panels.sessionWrapper.hAnchor
            offsetScale: panels.session.offsetScale
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
            deformMatrix: sessionBg.deformMatrix
        }
        BlurMask {
            target: panels.launcher
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: panels.launcher.vAnchor
            hAnchor: panels.launcher.hAnchor
            offsetScale: panels.launcher.offsetScale
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
            deformMatrix: launcherBg.deformMatrix
        }
        BlurMask {
            target: panels.dashboard
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: panels.dashboard.vAnchor
            hAnchor: panels.dashboard.hAnchor
            offsetScale: panels.dashboard.offsetScale
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
            deformMatrix: dashBg.deformMatrix
        }
        BlurMask {
            readonly property real trayInset: popoutBg.isFloatingTray ? (panels.popouts.currentMargin * (panels.popouts.current?.scaleOffset ?? 1)) : 0
            readonly property real trayAnimScale: Math.max(0.01, 1 - panels.popoutsWrapper.offsetScale)
            readonly property real trayHInset: popoutBg.isFloatingTray ? (panels.popoutsWrapper.isHorizontal ? trayInset / trayAnimScale : trayInset) : 0
            readonly property real trayVInset: popoutBg.isFloatingTray ? (panels.popoutsWrapper.isHorizontal ? trayInset : trayInset / trayAnimScale) : 0

            target: panels.popoutsWrapper
            live: popoutBg.shown
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop + trayVInset - (popoutBg.connectedToSidebar ? Tokens.spacing.extraLarge + 10 + Tokens.rounding.extraLarge : 0)
            blurOffsetBottom: root.blurOffsetBottom + trayVInset
            blurOffsetLeft: root.blurOffsetLeft + trayHInset
            blurOffsetRight: root.blurOffsetRight + trayHInset
            tuckX: panels.popoutsWrapper.activePanel.position === "left" ? -popoutBg.closeTuck : (panels.popoutsWrapper.activePanel.position === "right" ? popoutBg.closeTuck : 0)
            tuckY: panels.popoutsWrapper.activePanel.position === "top" ? -popoutBg.closeTuck : (panels.popoutsWrapper.activePanel.position === "bottom" ? popoutBg.closeTuck : 0)
            vAnchor: popoutBg.isFloatingTray ? "none" : panels.popoutsWrapper.vAnchor
            hAnchor: popoutBg.isFloatingTray ? "none" : panels.popoutsWrapper.hAnchor
            offsetScale: panels.popoutsWrapper.offsetScale
            radius: Surface.panelRounding
            invertedRadius: popoutBg.activePanel.isIsland ? 0 : Config.border.smoothing
            filletClipLeft: popoutBg.activePanel === dockPanel ? dockPanel.x : -1e9
            filletClipRight: popoutBg.activePanel === dockPanel ? dockPanel.x + dockPanel.width : 1e9
            filletClipTop: popoutBg.activePanel === dockPanel ? dockPanel.y : -1e9
            filletClipBottom: popoutBg.activePanel === dockPanel ? dockPanel.y + dockPanel.height : 1e9
            deformMatrix: popoutBg.deformMatrix
        }
        BlurMask {
            target: panels.utilities
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: panels.utilities.vAnchor
            hAnchor: panels.utilities.hAnchor
            offsetScale: panels.utilities.offsetScale
            invertedRadius: bar.isIsland ? 0 : Config.border.smoothing
            deformMatrix: utilsBg.deformMatrix
        }
        BlurMask {
            target: desktopContextMenu.visible ? desktopContextMenu.backgroundItem : null
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft + 1
            blurOffsetRight: root.blurOffsetRight
            vAnchor: desktopContextMenu.backgroundItem.vAnchor
            hAnchor: desktopContextMenu.backgroundItem.hAnchor
            offsetScale: desktopContextMenu.backgroundItem.offsetScale
            radius: Surface.panelRounding
            deformMatrix: contextMenuBg.deformMatrix
        }
        BlurMask {
            target: (visibilities.overview && !GlobalConfig.overview.disableWallpaperBlur && overviewWallpaperLayer.opacity <= 0.01 && !wallpaperLoader.active) ? panels.overview : null
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: "both"
            hAnchor: "both"
        }
        BlurMask {
            target: desktopContextMenu.visible && (desktopContextMenu.submenuOpen || desktopContextMenu.submenuPanel.hScale > 0) ? desktopContextMenu.submenuPanel : null
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: desktopContextMenu.submenuPanel.vAnchor
            hAnchor: desktopContextMenu.submenuPanel.hAnchor
            radius: Surface.panelRounding
            deformMatrix: contextSubmenuBg.deformMatrix
        }
        BlurMask {
            target: (panels.floatingOsd.active && panels.floatingOsd.contentLoader.item && panels.floatingOsd.contentLoader.scale > 0.001) ? panels.floatingOsd.panelItem : null
            contentItem: root.contentItem
            blurOffsetTop: root.blurOffsetTop
            blurOffsetBottom: root.blurOffsetBottom
            blurOffsetLeft: root.blurOffsetLeft
            blurOffsetRight: root.blurOffsetRight
            vAnchor: "none"
            hAnchor: "none"
            offsetScale: panels.floatingOsd.offsetScale
        }
    }

    BarComponents.TrayDragGhost {}

    DockEdgeAnchor {
        screen: root.screen
        source: "bar"
        position: Config.bar.position
        active: bar.visible && DockManager._shown("bar")
    }

    DockEdgeAnchor {
        screen: root.screen
        source: "dockPanel"
        position: Config.dockPanel.position
        active: DockManager._shown("dockPanel")
    }

    component DockEdgeAnchor: PanelWindow {
        id: edgeWin

        required property string source
        required property string position
        required property bool active

        visible: edgeWin.active
        WlrLayershell.namespace: "dock"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        color: "transparent"
        mask: Region {}
        implicitWidth: 1
        implicitHeight: 1

        anchors {
            left: edgeWin.position === "left" || edgeWin.position === "top" || edgeWin.position === "bottom"
            right: edgeWin.position === "right" || edgeWin.position === "top" || edgeWin.position === "bottom"
            top: edgeWin.position === "top" || edgeWin.position === "left" || edgeWin.position === "right"
            bottom: edgeWin.position === "bottom" || edgeWin.position === "left" || edgeWin.position === "right"
        }

        onVisibleChanged: {
            if (edgeWin.visible)
                DockManager.minimizeGeometriesDirty(edgeWin.screen.name, edgeWin.source);
        }

        Component.onCompleted: DockManager.registerMinimizeAnchor(edgeWin.screen.name, edgeWin.source, anchorItem)
        Component.onDestruction: DockManager.registerMinimizeAnchor(edgeWin.screen.name, edgeWin.source, null)

        Item {
            id: anchorItem

            anchors.fill: parent
        }
    }

    component PanelBg: BlobRect {
        required property Item panel
        property real deformAmount: 0.15

        group: panel.visible ? blobGroup : null
        visible: panel.visible
        x: panel.x + panels.leftMargin
        y: panel.y + panels.topMargin
        implicitWidth: panel.width
        implicitHeight: panel.height
        radius: Surface.panelRounding
        deformScale: (GlobalConfig.appearance.blurMask || !GlobalConfig.appearance.transparency.enabled) ? ((deformAmount * Config.appearance.deformScale) / 10000) : 0
        Config.screen: root.screen.name
    }
}
