import QtQuick
import QtQuick.Controls
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.bar as Bar
import qs.modules.bar.popouts as BarPopouts

CustomMouseArea {
    id: root

    required property ShellScreen screen
    required property BarPopouts.Wrapper popouts
    required property DrawerVisibilities visibilities
    required property Panels panels
    required property Bar.BarWrapper bar
    required property var dockPanel
    required property real borderThickness
    required property bool fullscreen
    required property bool capturesDismissClick
    property var focusGrab: null
    property bool dismissLauncher: false
    property point dragStart
    property bool dashboardShortcutActive
    property bool osdShortcutActive
    property bool utilitiesShortcutActive
    property bool sidebarShortcutActive
    readonly property bool isBarHorizontal: bar.isHorizontal
    // Something in this window that is not this item already has the focus: a panel's text
    // field focuses itself as it opens, and the drawer must not take it back.
    readonly property bool hasFocusedChild: root.Window.activeFocusItem !== null && root.Window.activeFocusItem !== root
    // A drawer counting down its hover delay. The screen edge lights up on this so
    // the wait has a visible reason; a delay of 0 never waits, so it never lights.
    readonly property bool dashboardHoverPending: Config.dashboard.hoverDelay > 0 && dashboardHoverTimer.running
    readonly property bool utilitiesHoverPending: Config.utilities.hoverDelay > 0 && utilitiesHoverTimer.running
    readonly property bool osdHoverPending: Config.osd.hoverDelay > 0 && osdHoverTimer.running

    // One dial for the edge light: brightness also sets how far it reaches, so
    // turning it down shrinks the glow instead of leaving a bright line inside a
    // wide dim band. 24px at the default 50, the full token at 100.
    function glowDepth(brightness: int): real {
        return Math.max(0, brightness) / 100 * Tokens.padding.extraExtraLarge;
    }

    function inBarArea(x: real, y: real): bool {
        if (bar.position === "left")
            return x < bar.x + bar.clampedThickness && y >= bar.y && y <= bar.y + bar.height;
        if (bar.position === "right")
            return x > bar.x + bar.width - bar.clampedThickness && y >= bar.y && y <= bar.y + bar.height;
        if (bar.position === "top")
            return y < bar.y + bar.clampedThickness && x >= bar.x && x <= bar.x + bar.width;
        if (bar.position === "bottom")
            return y > bar.y + bar.height - bar.clampedThickness && x >= bar.x && x <= bar.x + bar.width;
        return false;
    }
    function inDockPanelArea(x: real, y: real, requireVisible = false): bool {
        if (!dockPanel || dockPanel.disabled)
            return false;

        if (requireVisible || dockPanel.visible) {
            if (!dockPanel.visible)
                return false;
            return x >= dockPanel.x && x <= dockPanel.x + dockPanel.width
                && y >= dockPanel.y && y <= dockPanel.y + dockPanel.height;
        }

        const dockIslandMargin = dockPanel.isIsland ? Config.dockPanel.floatingMargin : 0;
        const barIslandMargin = bar.isIsland ? bar.islandMargin : 0;
        const barOffset = (bar.position === dockPanel.position) ? ((dockPanel.isHorizontal ? bar.implicitHeight : bar.implicitWidth) + barIslandMargin) : 0;
        const thickness = Math.max(Config.border.thickness, Config.dockPanel.dragThreshold, 20);
        const reach = (dockPanel.visible || dockPanel.pointerInReach) ? (dockPanel.contentThickness + dockIslandMargin + thickness) : thickness;

        if (dockPanel.position === "bottom") {
            const inY = y >= screen.height - barOffset - reach && y <= screen.height;
            const inX = x >= dockPanel.x && x <= dockPanel.x + dockPanel.width;
            return inY && inX;
        }
        if (dockPanel.position === "top") {
            const inY = y >= 0 && y <= barOffset + reach;
            const inX = x >= dockPanel.x && x <= dockPanel.x + dockPanel.width;
            return inY && inX;
        }
        if (dockPanel.position === "left") {
            const inX = x >= 0 && x <= barOffset + reach;
            const inY = y >= dockPanel.y && y <= dockPanel.y + dockPanel.height;
            return inX && inY;
        }
        if (dockPanel.position === "right") {
            const inX = x >= screen.width - barOffset - reach && x <= screen.width;
            const inY = y >= dockPanel.y && y <= dockPanel.y + dockPanel.height;
            return inX && inY;
        }
        return false;
    }
    function spanBounds(near: real, far: real, span: real): point {
        if (span >= 100)
            return Qt.point(near, far);
        const half = (far - near) * Math.max(0, span) / 200;
        const centre = (near + far) / 2;
        return Qt.point(centre - half, centre + half);
    }
    function withinPanelHeight(panel: Item, x: real, y: real, span = 100): bool {
        const b = root.panelHeightSpan(panel, span);
        return y >= b.x && y <= b.y;
    }
    // The span a panel's edge trigger covers, as bounds along that edge. The pointer
    // test and the edge glow both read this, so the light cannot land somewhere the
    // panel would not have opened from.
    function panelHeightSpan(panel: Item, span = 100): point {
        const panelY = panels.topMargin + panel.y;
        const panelHeight = panel.content ? panel.content.nonAnimHeight : panel.height;
        return spanBounds(panelY - Surface.panelRounding - panels.topMargin, panelY + panelHeight + Surface.panelRounding + panels.bottomMargin, span);
    }
    function panelWidthSpan(panel: Item, span = 100): point {
        const panelX = panels.leftMargin + panel.x;
        const panelWidth = panel.content ? panel.content.nonAnimWidth : panel.width;
        return spanBounds(panelX - Surface.panelRounding - panels.leftMargin, panelX + panelWidth + Surface.panelRounding + panels.rightMargin, span);
    }
    function withinPanelWidth(panel: Item, x: real, y: real, span = 100): bool {
        const b = root.panelWidthSpan(panel, span);
        return x >= b.x && x <= b.y;
    }
    function inLauncherPanel(x: real, y: real): bool {
        if (!panels.launcherAtOsLogo)
            return (inBottomPanel(panels.launcher, x, y, false, Config.launcher.hoverThickness, Config.launcher.hoverWidth) && withinPanelWidth(panels.launcher, x, y)) || inLauncherAvatar(x, y);
        const p = panels.launcher;
        const px = panels.leftMargin + p.x;
        const py = panels.topMargin + p.y;
        return (x >= px && x <= px + p.width && y >= py && y <= py + p.height) || inLauncherAvatar(x, y);
    }

    function inLeftPanel(panel: Item, x: real, y: real): bool {
        const panelWidth = panel.content ? panel.content.nonAnimWidth : panel.width;
        const panelHeight = panel.content ? panel.content.nonAnimHeight : panel.height;
        const panelPos = (panel === panels.popoutsWrapper && panel.activePanel) ? panel.activePanel.position : bar.position;

        if (panelPos === "left")
            return x < panels.leftMargin + panel.x + panelWidth && (withinPanelHeight(panel, x, y) || abovePopoutItem(panel, y));
        if (panelPos === "right")
            return x > screen.width - panels.rightMargin - panelWidth && (withinPanelHeight(panel, x, y) || abovePopoutItem(panel, y));
        if (panelPos === "top")
            return y < panels.topMargin + panel.y + panelHeight && (withinPanelWidth(panel, x, y) || abovePopoutItem(panel, x));
        if (panelPos === "bottom")
            return y > screen.height - panels.bottomMargin - panelHeight && (withinPanelWidth(panel, x, y) || abovePopoutItem(panel, x));
        return false;
    }
    function abovePopoutItem(panel: Item, coord: real): bool {
        const threshold = Math.max(Surface.panelRounding, (dockPanel ? dockPanel.itemSize / 2 : 24));
        return panel === panels.popoutsWrapper && !popouts.isDetached && Math.abs(coord - popouts.currentCenter) <= threshold;
    }
    function inRightPanel(panel: Item, x: real, y: real, edge = 0, span = 100): bool {
        const onLeft = bar.position === "right";
        const strip = Math.max(Config.border.minThickness, edge || (onLeft ? panels.leftMargin : panels.rightMargin));
        const closed = (panel.offsetScale ?? 0) >= 1 || panel.width <= 0; // qmllint disable missing-property

        if (onLeft) {
            const shown = panels.leftMargin + panel.x + panel.width;
            return x < (closed ? strip : Math.max(strip, shown)) && withinPanelHeight(panel, x, y, closed ? span : 100);
        }

        const shown = screen.width - (panels.leftMargin + panel.x);
        return x > screen.width - (closed ? strip : Math.max(strip, shown)) && withinPanelHeight(panel, x, y, closed ? span : 100);
    }
    function inTopPanel(panel: Item, x: real, y: real, edge = Config.border.thickness, span = 100): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        return y < Math.max(Config.border.minThickness, edge + panelHeight) && withinPanelWidth(panel, x, y, panelHeight > 0 ? 100 : span);
    }
    function inBottomPanel(panel: Item, x: real, y: real, isCorner = false, edge = Config.border.thickness, span = 100): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        const bottomMargin = panelHeight > 0 ? panels.bottomMargin : 0;
        return y > screen.height - Math.max(Config.border.minThickness, edge + panelHeight + bottomMargin) - (isCorner ? Config.border.roundingBottom : 0) && withinPanelWidth(panel, x, y, panelHeight > 0 ? 100 : span);
    }
    function inLauncherAvatar(x: real, y: real): bool {
        if (!panels.launcher.avatarVisible)
            return false;
        const av = panels.launcherAvatar;
        const avX = panels.leftMargin + av.x;
        const avY = panels.topMargin + av.y;
        return x >= avX && x <= avX + av.width && y >= avY && y <= avY + av.height;
    }
    function inOverviewCorner(x: real, y: real): string {
        const thickness = Config.overview.hoverThickness;
        if (Config.overview.hoverTopLeft && x <= thickness && y <= thickness) return "TopLeft";
        if (Config.overview.hoverTopRight && x >= screen.width - thickness && y <= thickness) return "TopRight";
        if (Config.overview.hoverBottomLeft && x <= thickness && y >= screen.height - thickness) return "BottomLeft";
        if (Config.overview.hoverBottomRight && x >= screen.width - thickness && y >= screen.height - thickness) return "BottomRight";
        return "";
    }
    function onWheel(event: WheelEvent): void {
        if (fullscreen)
            return;
        if (inBarArea(event.x, event.y)) {
            bar.handleWheel(isBarHorizontal ? event.x : event.y, event.angleDelta);
        }
    }

    anchors.fill: parent
    acceptedButtons: (fullscreen && !capturesDismissClick && !(root.focusGrab && (root.focusGrab.active || popouts.isDetached))) ? Qt.NoButton : Qt.AllButtons
    hoverEnabled: true
    Keys.onEscapePressed: {
        if (!root.panels.wantsKeyboard || !root.focusGrab)
            return;
        root.focusGrab.clear(true);
    }
    onPressed: event => {
        dragStart = Qt.point(event.x, event.y);

        if (dismissLauncher) {
            Visibilities.closeLauncher();
            return;
        }

        const grabActive = root.focusGrab && (root.focusGrab.active || popouts.isDetached);
        const menuOpen = Visibilities.contextPopoutOpen;
        const boxOpen = popouts.staysOpen && popouts.hasCurrent;

        if (grabActive || menuOpen || boxOpen) {
            let inside = false;

            if (inBarArea(event.x, event.y) || inDockPanelArea(event.x, event.y, true)) inside = true;
            else if (visibilities.launcher && inLauncherPanel(event.x, event.y)) inside = true;
            else if (visibilities.session && inRightPanel(panels.sessionWrapper, event.x, event.y)) inside = true;
            else if (visibilities.sidebar && inRightPanel(panels.sidebar, event.x, event.y)) inside = true;
            else if (visibilities.dashboard && inTopPanel(panels.dashboard, event.x, event.y, Config.dashboard.hoverThickness, Config.dashboard.hoverWidth) && withinPanelWidth(panels.dashboard, event.x, event.y)) inside = true;
            else if (visibilities.utilities && (bar.position === "bottom" ? inTopPanel(panels.utilities, event.x, event.y, Config.utilities.hoverThickness, Config.utilities.hoverWidth) : inBottomPanel(panels.utilities, event.x, event.y, true, Config.utilities.hoverThickness, Config.utilities.hoverWidth)) && withinPanelWidth(panels.utilities, event.x, event.y)) inside = true;
            else if (popouts.hasCurrent && inLeftPanel(panels.popoutsWrapper, event.x, event.y)) inside = true;

            if (!inside) {
                if (grabActive)
                    root.focusGrab.clear();
                if (menuOpen)
                    Visibilities.closeContextPopouts();
                if (boxOpen)
                    popouts.hasCurrent = false;
            }
        }
    }
    onContainsMouseChanged: {
        if (!containsMouse) {
            // No move event follows, so a pending open and its glow have to end here.
            dashboardHoverTimer.stop();
            utilitiesHoverTimer.stop();
            osdHoverTimer.stop();

            if (dockPanel)
                dockPanel.pointerInReach = false;

            if (!osdShortcutActive) {
                visibilities.osd = false;
                root.panels.osd.hovered = false;
            }

            if (Config.dashboard.showOnHover && !dashboardShortcutActive)
                visibilities.dashboard = false;

            if (Config.utilities.showOnHover && !utilitiesShortcutActive && !panels.utilities.menuOpen)
                visibilities.utilities = false;

            if (Config.sidebar.showOnHover && !sidebarShortcutActive && !Visibilities.sidebarPinned && !visibilities.sidebarHeld)
                visibilities.sidebar = false;

            // The pointer left the window, so it cannot be over a dock popout however
            // stale `mouseX`/`mouseY` look: let the timer decide (the bar path does the same).
            if (!popoutHideTimer.running)
                popoutHideTimer.start();
        } else {
            popoutHideTimer.stop();
        }
    }
    onPositionChanged: event => {
        if (popouts.isDetached)
            return;

        const x = event.x;
        const y = event.y;
        const dragX = x - dragStart.x;
        const dragY = y - dragStart.y;

        if (fullscreen) {
            root.panels.osd.hovered = inRightPanel(panels.osdWrapper, x, y, Config.osd.hoverThickness, Config.osd.hoverWidth);
            return;
        }

        if (!visibilities.bar && Config.bar.showOnHover)
            bar.pointerInReach = inBarArea(x, y);

        if (dockPanel && !visibilities.dockPanel && Config.dockPanel.showOnHover)
            dockPanel.pointerInReach = inDockPanelArea(x, y);

        if (pressed && inBarArea(dragStart.x, dragStart.y)) {
            if (bar.position === "left") {
                if (dragX > Config.bar.dragThreshold)
                    visibilities.bar = true;
                else if (dragX < -Config.bar.dragThreshold)
                    visibilities.bar = false;
            } else if (bar.position === "right") {
                if (dragX < -Config.bar.dragThreshold)
                    visibilities.bar = true;
                else if (dragX > Config.bar.dragThreshold)
                    visibilities.bar = false;
            } else if (bar.position === "top") {
                if (dragY > Config.bar.dragThreshold)
                    visibilities.bar = true;
                else if (dragY < -Config.bar.dragThreshold)
                    visibilities.bar = false;
            } else if (bar.position === "bottom") {
                if (dragY < -Config.bar.dragThreshold)
                    visibilities.bar = true;
                else if (dragY > Config.bar.dragThreshold)
                    visibilities.bar = false;
            }
        }

        if (dockPanel && pressed && inDockPanelArea(dragStart.x, dragStart.y)) {
            if (dockPanel.position === "left") {
                if (dragX > Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = true;
                else if (dragX < -Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = false;
            } else if (dockPanel.position === "right") {
                if (dragX < -Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = true;
                else if (dragX > Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = false;
            } else if (dockPanel.position === "top") {
                if (dragY > Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = true;
                else if (dragY < -Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = false;
            } else if (dockPanel.position === "bottom") {
                if (dragY < -Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = true;
                else if (dragY > Config.dockPanel.dragThreshold)
                    visibilities.dockPanel = false;
            }
        }

        if (panels.sidebar.offsetScale === 1) {
            const inOsd = inRightPanel(panels.osdWrapper, x, y, Config.osd.hoverThickness, Config.osd.hoverWidth);
            const showOsd = Config.osd.enabled && (Config.osd.showOnHover ? inOsd : (panels.osd.offsetScale < 1 && inOsd));

            if (!osdShortcutActive) {
                if (Config.osd.showOnHover && showOsd && !visibilities.osd) {
                    if (!osdHoverTimer.running)
                        osdHoverTimer.start();
                } else {
                    osdHoverTimer.stop();
                    visibilities.osd = showOsd;
                    root.panels.osd.hovered = showOsd;
                }
            } else if (inOsd) {
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            const showSidebar = bar.position === "right" ? pressed && dragStart.x < Math.max(Config.border.minThickness, panels.leftMargin + panels.sidebar.x + panels.sidebar.width) + Config.sidebar.grabWidth : pressed && dragStart.x > Math.min(screen.width - Config.border.minThickness, panels.leftMargin + panels.sidebar.x) - Config.sidebar.grabWidth;

            if (Config.sidebar.enabled && Config.sidebar.showOnHover && !pressed && !visibilities.sidebarSuspended) {
                const sidebarTop = panels.topMargin + panels.sidebar.y;
                const sidebarBottom = sidebarTop + panels.sidebar.height;
                const notificationsBottom = panels.topMargin + panels.notifications.y + panels.notifications.height;
                const triggerBottom = Math.min(sidebarBottom, Math.max(sidebarTop + Config.sidebar.minHoverThreshold, panels.notifAtTop ? notificationsBottom + borderThickness : 0));

                if (inRightPanel(panels.sidebar, x, y) && y <= triggerBottom)
                    visibilities.sidebar = true;
            }

            if (pressed && inRightPanel(panels.sessionWrapper, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                const showThreshold = bar.position === "right" ? Config.session.dragThreshold : -Config.session.dragThreshold;
                const hideThreshold = bar.position === "right" ? -Config.session.dragThreshold : Config.session.dragThreshold;

                if (Config.session.enabled && (bar.position === "right" ? dragX > showThreshold : dragX < showThreshold))
                    visibilities.session = true;
                else if (bar.position === "right" ? dragX < hideThreshold : dragX > hideThreshold)
                    visibilities.session = false;

                const showSidebarThreshold = bar.position === "right" ? Config.sidebar.dragThreshold : -Config.sidebar.dragThreshold;
                if (Config.sidebar.enabled && showSidebar && panels.session.offsetScale <= 0 && (bar.position === "right" ? dragX > showSidebarThreshold : dragX < showSidebarThreshold))
                    visibilities.sidebar = true;
            } else if (Config.sidebar.enabled && showSidebar && (bar.position === "right" ? dragX > Config.sidebar.dragThreshold : dragX < -Config.sidebar.dragThreshold)) {
                visibilities.sidebar = true;
            }
        } else {
            const outOfSidebar = bar.position === "right" ? x > panels.leftMargin + panels.sidebar.width * (1 - panels.sidebar.offsetScale) : x < screen.width - panels.sidebar.width * (1 - panels.sidebar.offsetScale);
            const inOsd = outOfSidebar && inRightPanel(panels.osdWrapper, x, y, Config.osd.hoverThickness, Config.osd.hoverWidth);
            const showOsd = Config.osd.enabled && (Config.osd.showOnHover ? inOsd : (panels.osd.offsetScale < 1 && inOsd));

            if (!osdShortcutActive) {
                if (Config.osd.showOnHover && showOsd && !visibilities.osd) {
                    if (!osdHoverTimer.running)
                        osdHoverTimer.start();
                } else {
                    osdHoverTimer.stop();
                    visibilities.osd = showOsd;
                    root.panels.osd.hovered = showOsd;
                }
            } else if (inOsd) {
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            // Closing follows the pointer the same way, unless the sidebar was
            // opened by its shortcut and the pointer has not reached it yet, or by a
            // click, which keeps it until it is clicked off.
            if (Config.sidebar.enabled && Config.sidebar.showOnHover && !pressed && !Visibilities.sidebarPinned && !visibilities.sidebarHeld) {
                const inSidebar = inRightPanel(panels.sidebar, x, y);
                const inSidebarArea = inSidebar || inRightPanel(panels.sessionWrapper, x, y) || inRightPanel(panels.utilities, x, y);

                if (inSidebar)
                    sidebarShortcutActive = false;
                else if (!sidebarShortcutActive && !inSidebarArea)
                    visibilities.sidebar = false;
            }

            if (pressed && outOfSidebar && inRightPanel(panels.sessionWrapper, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                const showThreshold = bar.position === "right" ? Config.session.dragThreshold : -Config.session.dragThreshold;
                const hideThreshold = bar.position === "right" ? -Config.session.dragThreshold : Config.session.dragThreshold;

                if (Config.session.enabled && (bar.position === "right" ? dragX > showThreshold : dragX < showThreshold))
                    visibilities.session = true;
                else if (bar.position === "right" ? dragX < hideThreshold : dragX > hideThreshold)
                    visibilities.session = false;
            }

            if (pressed && inRightPanel(panels.sidebar, dragStart.x, 0) && (bar.position === "right" ? dragX < -Config.sidebar.dragThreshold : dragX > Config.sidebar.dragThreshold))
                visibilities.sidebar = false;
        }

        if (Config.launcher.enabled && Config.launcher.showOnHover) {
            if (!visibilities.launcher && inBottomPanel(panels.launcher, x, y, false, Config.launcher.hoverThickness, Config.launcher.hoverWidth))
                visibilities.launcher = true;
        } else if (Config.launcher.enabled && pressed && inBottomPanel(panels.launcher, dragStart.x, dragStart.y, false, Config.launcher.hoverThickness, Config.launcher.hoverWidth) && withinPanelWidth(panels.launcher, x, y)) {
            if (dragY < -Config.launcher.dragThreshold)
                visibilities.launcher = true;
            else if (dragY > Config.launcher.dragThreshold)
                visibilities.launcher = false;
        }

        const showDashboard = Config.dashboard.enabled && Config.dashboard.showOnHover && inTopPanel(panels.dashboard, x, y, Config.dashboard.hoverThickness, Config.dashboard.hoverWidth);

        if (Config.dashboard.enabled && Config.dashboard.showOnHover) {
            if (!dashboardShortcutActive) {
                if (!showDashboard) {
                    dashboardHoverTimer.stop();
                    visibilities.dashboard = false;
                } else if (!visibilities.dashboard && !dashboardHoverTimer.running) {
                    dashboardHoverTimer.start();
                }
            } else if (showDashboard) {
                dashboardShortcutActive = false;
            }
        }

        if (Config.dashboard.enabled && pressed && inTopPanel(panels.dashboard, dragStart.x, dragStart.y, Config.dashboard.hoverThickness, Config.dashboard.hoverWidth) && withinPanelWidth(panels.dashboard, x, y)) {
            if (dragY > Config.dashboard.dragThreshold)
                visibilities.dashboard = true;
            else if (dragY < -Config.dashboard.dragThreshold)
                visibilities.dashboard = false;
        }

        const isDockPopout = popouts.sourcePanel === "dockPanel" || popouts.isDockPanelPopout;
        const inCallingPanel = isDockPopout ? inDockPanelArea(x, y, true) : inBarArea(x, y);

        if (inCallingPanel) {
            if (!isDockPopout) {
                bar.checkPopout(isBarHorizontal ? x : y);
            }
            popoutHideTimer.stop();
        } else {
            if (!isDockPopout) {
                bar.resetHover();
            }
            if ((!TrayRegistry.isTrayPopout(popouts.currentName) || (Config.bar.popouts.tray && ((popouts.current as StackView)?.depth ?? 0) <= 1))
                && !inLeftPanel(panels.popoutsWrapper, x, y)) {
                if (!popoutHideTimer.running) popoutHideTimer.start();
            } else {
                popoutHideTimer.stop();
            }
        }

        const isUtilitiesOnLeft = bar.position === "right";
        const inUtilitiesAreaClosed = isUtilitiesOnLeft ? x <= (screen.width / 2) : (x >= (screen.width / 2) && (bar.position === "bottom" ? x <= (screen.width - 200) : true));
        const inUtilitiesAreaOpen = x >= 0 && x <= screen.width;

        const utilitiesMenuOpen = panels.utilities.menuOpen;
        const inUtilitiesArea = bar.position === "bottom"
            ? inTopPanel(panels.utilities, x, y, Config.utilities.hoverThickness, Config.utilities.hoverWidth) && (root.visibilities.utilities ? inUtilitiesAreaOpen : inUtilitiesAreaClosed)
            : inBottomPanel(panels.utilities, x, y, true, Config.utilities.hoverThickness, Config.utilities.hoverWidth) && (root.visibilities.utilities ? inUtilitiesAreaOpen : inUtilitiesAreaClosed);
        const showUtilities = Config.utilities.enabled && Config.utilities.showOnHover && !popouts.hasCurrent && panels.popoutsWrapper.offsetScale > 0.99 && (inUtilitiesArea || (root.visibilities.utilities && utilitiesMenuOpen));

        if (Config.utilities.enabled && Config.utilities.showOnHover) {
            if (!utilitiesShortcutActive) {
                if (!showUtilities) {
                    utilitiesHoverTimer.stop();
                    visibilities.utilities = false;
                } else if (!visibilities.utilities && !utilitiesHoverTimer.running) {
                    utilitiesHoverTimer.start();
                }
            } else if (showUtilities) {
                utilitiesShortcutActive = false;
            }
        }

        if (Config.utilities.enabled && pressed) {
            const inUtilitiesDragStart = bar.position === "bottom"
                ? inTopPanel(panels.utilities, dragStart.x, dragStart.y, Config.utilities.hoverThickness, Config.utilities.hoverWidth)
                : inBottomPanel(panels.utilities, dragStart.x, dragStart.y, true, Config.utilities.hoverThickness, Config.utilities.hoverWidth);

            if (inUtilitiesDragStart && (bar.position === "bottom" ? withinPanelWidth(panels.utilities, x, y) : withinPanelWidth(panels.utilities, x, y))) {
                if (bar.position === "bottom") {
                    if (dragY > Config.utilities.dragThreshold)
                        visibilities.utilities = true;
                    else if (dragY < -Config.utilities.dragThreshold)
                        visibilities.utilities = false;
                } else {
                    if (dragY < -Config.utilities.dragThreshold)
                        visibilities.utilities = true;
                    else if (dragY > Config.utilities.dragThreshold)
                        visibilities.utilities = false;
                }
            }
        }

        if (utilitiesShortcutActive) {
            const inUtilitiesAreaOpen = x >= 0 && x <= screen.width;
            const stillInUtilitiesArea = utilitiesMenuOpen || (bar.position === "bottom" ? inTopPanel(panels.utilities, x, y, Config.utilities.hoverThickness, Config.utilities.hoverWidth) && inUtilitiesAreaOpen : inBottomPanel(panels.utilities, x, y, true, Config.utilities.hoverThickness, Config.utilities.hoverWidth) && inUtilitiesAreaOpen);
            if (!stillInUtilitiesArea) {
                utilitiesShortcutActive = false;
            }
        }

        if (Config.overview.enabled && !visibilities.overview) {
            if (Config.overview.showOnHover) {
                if (inOverviewCorner(x, y) !== "") {
                    Visibilities.setOverview(true);
                }
            } else if (pressed) {
                if (inOverviewCorner(dragStart.x, dragStart.y) !== "") {
                    if (Math.hypot(dragX, dragY) > Config.overview.dragThreshold) {
                        Visibilities.setOverview(true);
                    }
                }
            }
        }
    }

    Binding {
        target: root
        property: "focus"
        when: root.panels.wantsKeyboard && !root.hasFocusedChild
        value: true
        restoreMode: Binding.RestoreBindingOrValue
    }

    // Hover intent: a pointer crossing an edge is there for a frame or two, so
    // opening waits until it has rested inside the trigger band for the panel's
    // hoverDelay. Leaving the band stops the timer, which is what keeps a near
    // miss from opening anything. A delay of 0 opens as soon as the band is
    // entered, which is the behaviour these three panels had before.
    Timer {
        id: dashboardHoverTimer

        interval: Math.max(0, Config.dashboard.hoverDelay)
        onTriggered: {
            // Leaving for another screen sends no further move event, so the
            // pointer can be gone by the time this fires.
            if (!root.containsMouse)
                return;
            visibilities.dashboard = true;
        }
    }

    Timer {
        id: utilitiesHoverTimer

        interval: Math.max(0, Config.utilities.hoverDelay)
        onTriggered: {
            if (!root.containsMouse)
                return;
            visibilities.utilities = true;
        }
    }

    Timer {
        id: osdHoverTimer

        interval: Math.max(0, Config.osd.hoverDelay)
        onTriggered: {
            if (!root.containsMouse)
                return;
            visibilities.osd = true;
            root.panels.osd.hovered = true;
        }
    }

    Timer {
        id: popoutHideTimer

        interval: 150
        onTriggered: {
            if (popouts.isContextPopout || panels.popoutsWrapper.hovered)
                return;
            if (popouts.staysOpen)
                return;
            // A drag out of the bar opens the box under the pointer, which is
            // outside every panel until the pointer reaches it: taking the panel
            // away mid-gesture would leave the drag with nothing to land on.
            if (TrayDrag.active)
                return;
            const isDockPopout = popouts.sourcePanel === "dockPanel" || popouts.isDockPanelPopout;
            if (isDockPopout && root.containsMouse && (inDockPanelArea(root.mouseX, root.mouseY, true) || inLeftPanel(panels.popoutsWrapper, root.mouseX, root.mouseY)))
                return;
            if (!TrayRegistry.isTrayPopout(popouts.currentName) || ((popouts.current as StackView)?.depth ?? 0) <= 1) {
                popouts.hasCurrent = false;
                bar.closeTray();
            }
        }
    }
    Connections {
        function onLauncherChanged() {
            if (!root.visibilities.launcher) {
                root.dashboardShortcutActive = false;
                root.osdShortcutActive = false;
                root.utilitiesShortcutActive = false;
                root.sidebarShortcutActive = false;

                const inDashboardArea = root.inTopPanel(root.panels.dashboard, root.mouseX, root.mouseY, Config.dashboard.hoverThickness, Config.dashboard.hoverWidth);
                const inOsdArea = root.inRightPanel(root.panels.osdWrapper, root.mouseX, root.mouseY, Config.osd.hoverThickness, Config.osd.hoverWidth);

                if (!inDashboardArea) {
                    root.visibilities.dashboard = false;
                }
                if (!inOsdArea) {
                    root.visibilities.osd = false;
                    root.panels.osd.hovered = false;
                }
            }
        }
        function onDashboardChanged() {
            if (root.visibilities.dashboard) {
                const inDashboardArea = root.inTopPanel(root.panels.dashboard, root.mouseX, root.mouseY, Config.dashboard.hoverThickness, Config.dashboard.hoverWidth);
                if (!inDashboardArea) {
                    root.dashboardShortcutActive = true;
                }
            } else {
                root.dashboardShortcutActive = false;
            }
        }
        function onOsdChanged() {
            if (root.visibilities.osd) {
                const inOsdArea = root.inRightPanel(root.panels.osdWrapper, root.mouseX, root.mouseY, Config.osd.hoverThickness, Config.osd.hoverWidth);
                if (!inOsdArea) {
                    root.osdShortcutActive = true;
                }
            } else {
                root.osdShortcutActive = false;
            }
        }
        function onUtilitiesChanged() {
            if (root.visibilities.utilities) {
                const margin = (root.visibilities.utilities || root.bar.position !== "bottom") ? 0 : 200;
                const inUtilitiesArea = root.bar.position === "bottom" ? root.inTopPanel(root.panels.utilities, root.mouseX, root.mouseY, Config.utilities.hoverThickness, Config.utilities.hoverWidth) && root.mouseX >= margin && root.mouseX <= screen.width - margin : root.inBottomPanel(root.panels.utilities, root.mouseX, root.mouseY, true, Config.utilities.hoverThickness, Config.utilities.hoverWidth) && root.mouseX >= margin && root.mouseX <= screen.width - margin;
                if (!inUtilitiesArea) {
                    root.utilitiesShortcutActive = true;
                }
            } else {
                root.utilitiesShortcutActive = false;
            }
        }
        function onSidebarChanged() {
            if (root.visibilities.sidebar) {
                const inSidebarArea = root.inRightPanel(root.panels.sidebar, root.mouseX, root.mouseY) || root.inRightPanel(root.panels.sessionWrapper, root.mouseX, root.mouseY) || root.inRightPanel(root.panels.utilities, root.mouseX, root.mouseY);
                if (!inSidebarArea)
                    root.sidebarShortcutActive = true;
            } else {
                root.sidebarShortcutActive = false;
            }
        }

        target: root.visibilities
    }
    Connections {
        function onPointerHoveredChanged(): void {
            if (!root.dockPanel)
                return;
            const isDockPopout = popouts.sourcePanel === "dockPanel" || popouts.isDockPanelPopout;
            if (!isDockPopout)
                return;

            if (root.containsMouse && (inDockPanelArea(root.mouseX, root.mouseY, true) || inLeftPanel(panels.popoutsWrapper, root.mouseX, root.mouseY))) {
                popoutHideTimer.stop();
            } else if (!panels.popoutsWrapper.hovered && !popoutHideTimer.running) {
                popoutHideTimer.start();
            }
        }

        target: root.dockPanel
    }
    Config.screen: screen.name
}
