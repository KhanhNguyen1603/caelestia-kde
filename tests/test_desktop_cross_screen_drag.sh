#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ICONS="$REPO_ROOT/shell/modules/background/DesktopIcons.qml"
ICONS_SRC="$(cat "$ICONS")"
DRAG="$REPO_ROOT/shell/services/DesktopDrag.qml"
DRAG_SRC="$(cat "$DRAG")"
ENGINE="$REPO_ROOT/shell/modules/background/desktopicons/LayoutEngine.js"
LAYOUT="$REPO_ROOT/shell/services/DesktopLayout.qml"
LAYOUT_SRC="$(cat "$LAYOUT")"

have_node() {
    command -v node >/dev/null 2>&1
}

function_body() {
    python3 - "$1" "$2" <<'PYEOF'
import re
import sys

path, name = sys.argv[1], sys.argv[2]
text = open(path).read()
match = re.search(r"^    function " + re.escape(name) + r"\(.*?^    \}", text, re.M | re.S)
if not match:
    print("", end="")
else:
    print(match.group(0), end="")
PYEOF
}

test_the_drag_session_is_shared_between_screens() {
    assert_contains "$DRAG_SRC" 'pragma Singleton' "the drag session must be one instance for the whole desktop"
    assert_contains "$DRAG_SRC" 'readonly property bool active: keys.length > 0' \
        "the session must know when a desktop drag is running"
    assert_contains "$DRAG_SRC" 'property string screen: ""' \
        "the session must remember where the drag started"
    assert_contains "$DRAG_SRC" 'function start(keys: var, group: string, anchor: string, hotSpot: point, screen: string): void' \
        "starting a drag must publish the whole session"
    assert_contains "$DRAG_SRC" 'function finish(): void' "the session must be cleared when the drag ends"

    local start end
    start="$(function_body "$ICONS" startDrag)"
    end="$(function_body "$ICONS" endDrag)"
    assert_contains "$start" 'DesktopDrag.start(keys, fromGroup, anchor, hotSpot, screenData.name);' \
        "a desktop drag must publish its items and its screen"
    assert_contains "$start" 'DesktopDrag.start(' "the drag must be published before it becomes active"
    assert_contains "$end" 'Qt.callLater(() => DesktopDrag.finish());' \
        "the shared session must outlive the source's drag-finished signal by a tick"
}

test_a_foreign_drag_is_adopted_not_treated_as_a_file_drop() {
    local adopt reset internal
    adopt="$(function_body "$ICONS" adoptForeignDrag)"
    reset="$(function_body "$ICONS" resetForeignDrag)"
    internal="$(function_body "$ICONS" isInternal)"

    assert_contains "$adopt" 'if (drag.source === dragSource || !DesktopDrag.active || DesktopDrag.screen === screenName)' \
        "only a live drag that started on another screen must be adopted"
    assert_contains "$adopt" 'dragKeys = DesktopDrag.keys;' "the target screen must take over the dragged keys"
    assert_contains "$adopt" 'foreignDrag = true;' "the target screen must know the drag came from elsewhere"
    assert_contains "$reset" 'foreignDrag = false;' "leaving or dropping must forget the foreign drag"
    assert_contains "$internal" 'return DesktopDrag.active && DesktopDrag.screen !== screenName;' \
        "a drag started on another monitor is still a desktop drag even if the adopted keys were cleared"

    assert_contains "$ICONS_SRC" 'onEntered: drag => {' "the drop area must adopt the drag when entered"
    assert_contains "$ICONS_SRC" 'root.adoptForeignDrag(drag);' "enter and move handlers must adopt a foreign drag"
    assert_contains "$ICONS_SRC" 'root.resetForeignDrag();' "leaving and dropping must clear the borrowed session"
}

test_a_cross_screen_drop_only_plans_against_the_target_screen() {
    local dropbase commit preview
    dropbase="$(function_body "$ICONS" dropBase)"
    commit="$(function_body "$ICONS" commitDrop)"
    preview="$(function_body "$ICONS" updateDropPreview)"

    assert_contains "$dropbase" 'if (!foreignDrag)' "a local drag keeps planning against this screen"
    assert_contains "$dropbase" 'belongsToThisScreen(DesktopLayout.positions[key])' \
        "the plan must know which items this screen owns"
    assert_contains "$dropbase" 'return Engine.screenBase(DesktopLayout.positions, keys, owned);' \
        "a foreign drop must be planned from the target screen's items plus the dragged ones"
    assert_contains "$commit" 'adoptForeignDrag(drop);' \
        "the commit must not depend on the drop area having adopted earlier"
    assert_contains "$commit" 'const current = dropBase(keys);' \
        "the commit must plan on the base dropBase decides"
    assert_contains "$commit" 'Engine.planMove(current, keys,' \
        "a manual move must move the dragged items inside that base"
    assert_contains "$preview" 'const base = dropBase(moving);' \
        "the preview must show the same plan the commit will use"
}

test_engine_keeps_other_screens_out_of_the_plan() {
    have_node || { skip_test "node is not installed"; return 0; }
    check_js "screenBase must keep only the target screen's items and the dragged ones" \
        "$ENGINE" Engine '
const positions = {
    "f/a": { col: 0, row: 0, screen: "DP-1" },
    "f/b": { col: 1, row: 0, screen: "DP-1" },
    "f/c": { col: 3, row: 2, screen: "DP-2" },
    "w/clock": { col: 0, row: 3, screen: "DP-2" }
};
const owned = { "f/c": true, "w/clock": true };
const base = Engine.screenBase(positions, ["f/a"], owned);
assert.deepStrictEqual(Object.keys(base).sort(), ["f/a", "f/c", "w/clock"]);'
}

test_a_cross_screen_move_lands_on_the_target_grid() {
    have_node || { skip_test "node is not installed"; return 0; }
    check_js "a foreign drop must land where it is dropped and move the target's items aside" \
        "$ENGINE" Engine '
const positions = {
    "f/a": { col: 4, row: 4, screen: "DP-1" },
    "f/b": { col: 0, row: 0, screen: "DP-2" },
    "f/c": { col: 1, row: 0, screen: "DP-2" }
};
const owned = { "f/a": false, "f/b": true, "f/c": true };
const base = Engine.screenBase(positions, ["f/a"], owned);
const out = Engine.planMove(base, ["f/a"], "f/a", { col: 0, row: 0 }, 6, 4, {}, []);
assert.deepStrictEqual(out["f/a"], { col: 0, row: 0, screen: "DP-1" });
// The item the drop landed on steps aside, still on this screen and on the grid.
assert.ok(out["f/b"].col !== 0 || out["f/b"].row !== 0, "the item under the drop must move aside");
assert.strictEqual(out["f/b"].screen, "DP-2");
assert.ok(Engine.inGrid(out["f/b"], 6, 4, { w: 1, h: 1 }));'
}

test_the_models_resync_when_an_item_changes_screen() {
    local set_positions
    set_positions="$(function_body "$LAYOUT" setPositions)"

    assert_contains "$LAYOUT_SRC" 'signal screenAssignmentsChanged()' \
        "the layout must announce an item entering or leaving a screen"
    assert_contains "$set_positions" 'before[key] = positions[key].screen ?? "";' \
        "the old screen of every item must be recorded"
    assert_contains "$set_positions" 'if ((positions[key].screen ?? "") !== (before[key] ?? ""))' \
        "only a screen change must count as an assignment change"
    assert_contains "$set_positions" 'if (!(key in positions))' \
        "an item removed from the layout also changes the assignments"
    assert_contains "$set_positions" 'screenAssignmentsChanged();' \
        "the signal must be emitted when the assignments change"

    assert_contains "$ICONS_SRC" 'function onScreenAssignmentsChanged(): void {' \
        "each screen must listen for items arriving or leaving"
    assert_contains "$ICONS_SRC" 'Qt.callLater(root.syncEntries);' \
        "a screen that gains or loses an item must rebuild its models"
}

run_tests
