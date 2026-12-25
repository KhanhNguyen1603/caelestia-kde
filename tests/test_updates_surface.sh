#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON="$REPO_ROOT/shell/modules/nexus/common"
MODEL="$COMMON/updateModel.js"
RECORDS="$COMMON/updateRecords.js"
CHECKER="$REPO_ROOT/shell/services/UpdateChecker.qml"
HISTORY_LIB="$REPO_ROOT/scripts/lib/update-history.sh"
STATUS="$REPO_ROOT/shell/services/UpdateStatus.qml"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/UpdatesPage.qml"
HISTORY="$COMMON/UpdateHistory.qml"
ROW="$COMMON/HistoryEntryRow.qml"
DAY_HEADER="$COMMON/HistoryDayHeader.qml"
DIVIDER="$COMMON/HistoryDivider.qml"
IDENTITY="$COMMON/UpdateIdentity.qml"
HERO="$COMMON/UpdateHero.qml"
PROGRESS="$COMMON/UpdateProgress.qml"
NOTES="$COMMON/UpdateNotes.qml"
RUNS="$COMMON/UpdateRuns.qml"
DETAILS="$COMMON/UpdateDetails.qml"
POPOUT="$REPO_ROOT/shell/modules/bar/popouts/Updates.qml"
LAUNCH="$REPO_ROOT/shell/utils/Launch.qml"
INDICATOR="$REPO_ROOT/shell/modules/bar/components/UpdateIndicator.qml"
REGISTRY="$REPO_ROOT/shell/modules/nexus/PageCompRegistry.qml"
NEXUS_STATE="$REPO_ROOT/shell/modules/nexus/NexusState.qml"

commit() {
    printf '{hash:"%s",fullHash:"%s",subject:"%s",author:"Solanaceae",date:"today",isMerge:%s}' \
        "$1" "$1" "$2" "${3:-false}"
}

test_a_commit_list_marks_the_installed_commit_and_what_is_new() {
    local commits
    commits="[$(commit aaa 'feat: one'),$(commit bbb 'fix: two'),$(commit ccc 'chore: three')]"

    check_js "states are read off the installed commit" "$MODEL" "Model" "
const out = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: $commits, installedCommitHash: 'bbb'});
assert.deepStrictEqual(out.map(e => e.state), ['available', 'current', 'past']);
assert.deepStrictEqual(out.map(e => e.title), ['one', 'two', 'three'], 'the conventional-commit prefix is stripped');
"

    check_js "an unknown install marks the newest commit as current" "$MODEL" "Model" "
const out = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: $commits, installedCommitHash: ''});
assert.deepStrictEqual(out.map(e => e.state), ['current', 'past', 'past']);
"
}

test_a_release_list_marks_the_installed_version() {
    check_js "releases above the installed one are available" "$MODEL" "Model" "
const out = Model.deriveEntries({versionSummaryMode: true, availableVersions: ['2.9.0', '2.8.0', '2.7.0'], currentVersion: '2.7.0', commits: [], installedCommitHash: ''});
assert.deepStrictEqual(out.map(e => e.state), ['available', 'available', 'current']);
assert.strictEqual(out[0].label, '2.9.0', 'the tag is shown without its v');
assert.ok(out[0].url.endsWith('/releases/tag/2.9.0'), 'each release links to its notes');
"

    check_js "a version the list does not contain leaves the newest as current" "$MODEL" "Model" "
const out = Model.deriveEntries({versionSummaryMode: true, availableVersions: ['2.9.0', '2.8.0'], currentVersion: '9.9.9', commits: [], installedCommitHash: ''});
assert.deepStrictEqual(out.map(e => e.state), ['current', 'past']);
"

    check_js "release notes travel with the release they belong to" "$MODEL" "Model" "
const out = Model.deriveEntries({versionSummaryMode: true, availableVersions: ['2.9.0'], currentVersion: '2.8.0', commits: [{subject: '2.9.0', details: 'what changed'}], installedCommitHash: ''});
assert.strictEqual(out[0].details, 'what changed');
"
}

test_merges_and_housekeeping_are_internal_but_the_installed_commit_is_not() {
    check_js "internal commits are the bookkeeping ones" "$MODEL" "Model" "
assert.strictEqual(Model.isInternal({isRelease: false, isMerge: true, state: 'available', type: ''}), true, 'a merge carries no change of its own');
assert.strictEqual(Model.isInternal({isRelease: false, isMerge: false, state: 'available', type: 'chore'}), true);
assert.strictEqual(Model.isInternal({isRelease: false, isMerge: false, state: 'available', type: 'feat'}), false, 'a feature is what the reader came for');
assert.strictEqual(Model.isInternal({isRelease: false, isMerge: true, state: 'current', type: ''}), false, 'the installed commit is always shown');
assert.strictEqual(Model.isInternal({isRelease: true, isMerge: false, state: 'available', type: ''}), false);
assert.strictEqual(Model.isInternal({isRelease: false, isMerge: true, state: 'available', type: '', children: [{subject: 'fix: a real fix'}]}), false, 'a pull request is judged by what it landed');
assert.strictEqual(Model.isInternal({isRelease: false, isMerge: true, state: 'available', type: '', children: [{subject: 'chore: tidy'}, {subject: 'docs: words'}]}), true, 'one carrying only housekeeping stays out of the way');
assert.strictEqual(Model.isInternal({isRelease: false, isMerge: true, state: 'available', type: '', children: [{subject: 'Update OsIcon.qml'}]}), false, 'an untyped child is still a change');
"
}

test_the_collapsed_history_keeps_the_newest_and_your_build() {
    local commits
    commits="[$(commit a1 'feat: a'),$(commit a2 'feat: b'),$(commit a3 'feat: c'),$(commit a4 'feat: d'),$(commit cur 'feat: installed'),$(commit p1 'feat: old')]"

    check_js "collapsed keeps the newest few and then your build" "$MODEL" "Model" "
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: $commits, installedCommitHash: 'cur'});
const out = Model.historyRows(entries, {limit: 3});
assert.deepStrictEqual(out.rows.map(r => r.kind), ['entry','entry','entry','divider','entry'], 'the divider marks where your build sits');
assert.deepStrictEqual(out.rows.filter(r => r.kind === 'entry').map(r => r.entry.id), ['a1','a2','a3','cur']);
assert.strictEqual(out.newerCount, 4);
assert.strictEqual(out.hiddenNewer, 1, 'the rest of the run is one control away');
assert.strictEqual(out.olderCount, 1, 'and everything older is still counted');
assert.strictEqual(out.hiddenOlder, 1);
assert.strictEqual(out.hasCurrent, true);
assert.strictEqual(out.isCommitList, true);
"

    check_js "expanding shows the whole run and what came before" "$MODEL" "Model" "
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: $commits, installedCommitHash: 'cur'});
const out = Model.historyRows(entries, {limit: 3, expanded: true});
assert.strictEqual(out.rows.filter(r => r.kind === 'entry').length, 6);
assert.strictEqual(out.hiddenNewer, 0);
assert.strictEqual(out.hiddenOlder, 0);
assert.strictEqual(out.rows[out.rows.length - 1].isOlder, true, 'older rows say so, so they can be muted');
"

    check_js "a build off the channel still shows its history" "$MODEL" "Model" "
const commits = [$(commit a1 'feat: a'),$(commit a2 'feat: b')];
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: commits, installedCommitHash: 'gone', offBranch: true});
assert.deepStrictEqual(entries.map(e => e.state), ['past', 'past'], 'nothing is newer than a build that is not on the channel');
const out = Model.historyRows(entries, {limit: 1});
assert.strictEqual(out.hasCurrent, false, 'there is no divider to draw');
assert.strictEqual(out.rows.length, 0, 'and the older rows wait behind a control');
assert.strictEqual(out.hiddenOlder, 2);
const shown = Model.historyRows(entries, {expanded: true});
assert.deepStrictEqual(shown.rows.map(r => r.entry.id), ['a1', 'a2']);
"

    check_js "a release list reads the same way" "$MODEL" "Model" "
const versions = ['9.0.0','8.0.0','7.0.0','6.0.0','5.0.0','4.0.0','3.0.0'];
const entries = Model.deriveEntries({versionSummaryMode: true, availableVersions: versions, currentVersion: '7.0.0', commits: [], installedCommitHash: ''});
const out = Model.historyRows(entries, {limit: 3});
assert.deepStrictEqual(out.rows.filter(r => r.kind === 'entry').map(r => r.entry.label), ['9.0.0','8.0.0','7.0.0'], 'two newer, then the installed release');
assert.strictEqual(out.newerCount, 2);
assert.strictEqual(out.olderCount, 4);
assert.strictEqual(out.isCommitList, false);
"

    check_js "a build off the channel reads as recent history" "$MODEL" "Model" "
const commits = [$(commit a1 'feat: a'),$(commit a2 'feat: b')];
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: commits, installedCommitHash: 'gone', offBranch: true});
const out = Model.historyRows(entries, {limit: 1, offBranch: true});
assert.strictEqual(out.recentCount, 2, 'nothing is newer or older when the build is not on the channel');
assert.strictEqual(out.rows.length, 1, 'so the list simply shows the newest one');
assert.strictEqual(out.rows[0].isNewer, false, 'and offers no install for a build it cannot compare');
assert.strictEqual(out.rows[0].isOlder, false);
assert.strictEqual(out.hiddenRecent, 1);
"

    check_js "a build the window never reached still gets its divider" "$MODEL" "Model" "
const commits = [$(commit a1 'feat: a'),$(commit a2 'feat: b'),$(commit a3 'feat: c')];
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: commits, installedCommitHash: 'far'});
const out = Model.historyRows(entries, {limit: 2, installed: {id: 'far', label: 'far'}});
assert.deepStrictEqual(out.rows.map(r => r.kind), ['entry','entry','divider'], 'the divider says where the reader is even when their commit is 30 rows down');
assert.strictEqual(out.rows[2].label, 'far');
assert.strictEqual(out.hasCurrent, false, 'the row itself is not loaded, so it is not printed as an entry');
"
}

test_housekeeping_is_counted_and_can_be_revealed() {
    local commits
    commits="[$(commit n1 'feat: visible'),$(commit n2 'chore: build noise'),$(commit n3 'refactor: internal'),$(commit n4 'Merge pull request #12 from x/y' true)]"

    check_js "hidden housekeeping is counted, not shown" "$MODEL" "Model" "
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: $commits, installedCommitHash: 'n1'});
const out = Model.historyRows(entries, {});
assert.deepStrictEqual(out.rows.filter(r => r.kind === 'entry').map(r => r.entry.id), ['n1'], 'only your build survives the defaults');
assert.strictEqual(out.housekeepingCount, 3, 'and the filter says how much it is hiding');
assert.strictEqual(out.newerCount, 0);
"

    check_js "revealing housekeeping marks those rows" "$MODEL" "Model" "
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: $commits, installedCommitHash: 'n1'});
const out = Model.historyRows(entries, {showHousekeeping: true, expanded: true});
assert.strictEqual(out.rows.filter(r => r.kind === 'entry' || r.kind === 'pull').length, 4);
assert.strictEqual(out.rows.filter(r => r.isHousekeeping).length, 3, 'so the row can be muted rather than dropped');
"
}
test_the_digest_says_what_changed_not_just_how_many() {
    check_js "a pull request reads as its number, title and size" "$MODEL" "Model" "
const merge = Model.prFromSubject('Merge pull request #1512 from caelestia-kde/fix/screenshot-notification-language');
assert.strictEqual(merge.number, '1512');
assert.strictEqual(merge.title, 'Screenshot notification language', 'the branch slug becomes a sentence');
assert.strictEqual(Model.prFromSubject('feat(bar): add tray (#1500)').number, '1500', 'a squash merge is recognised by its suffix');
assert.strictEqual(Model.prFromSubject('fix: no pull request here'), null);
assert.strictEqual(Model.prFromSubject(''), null);
"

    check_js "areas are named the way a reader talks about the shell" "$MODEL" "Model" "
assert.strictEqual(Model.areaForPath('shell/modules/bar/Bar.qml'), 'the bar');
assert.strictEqual(Model.areaForPath('shell/modules/nexus/pages/UpdatesPage.qml'), 'settings');
assert.strictEqual(Model.areaForPath('.github/workflows/ci.yml'), 'CI');
assert.strictEqual(Model.areaForPath('src/bin/caelestia-update'), 'the updater');
assert.strictEqual(Model.areaForPath('docs/TROUBLESHOOTING.md'), 'docs');
const areas = Model.areasForPaths(['shell/modules/bar/A.qml','shell/modules/bar/B.qml','docs/x.md']);
assert.deepStrictEqual(areas.map(a => a.area + ':' + a.count), ['the bar:2','docs:1']);
"

    check_js "days group the list" "$MODEL" "Model" "
const now = Date.now();
const commits = [
    {hash:'a',fullHash:'a',subject:'feat: now',author:'a',date:'today',dateMs: now, files:[],tags:[],children:[],childCount:0},
    {hash:'b',fullHash:'b',subject:'feat: yesterday',author:'a',date:'today',dateMs: now - 86400000, files:[],tags:[],children:[],childCount:0}
];
const entries = Model.deriveEntries({versionSummaryMode:false, availableVersions:[], currentVersion:'unknown', commits: commits, installedCommitHash:'zzz'});
const out = Model.historyRows(entries, {limit: 5});
assert.deepStrictEqual(out.rows.map(r => r.kind), ['day','entry','day','entry'], 'each day is announced once');
"

    check_js "the copied digest reads as text" "$MODEL" "Model" "
const rows = [
    {kind:'day', dayMs: 0},
    {kind:'pull', entry:{prNumber:'12', prTitle:'Reduce comment churn', childCount:2, title:'Reduce comment churn'}},
    {kind:'entry', entry:{title:'restore dock context metrics', label:'abc'}},
    {kind:'divider', label:'a81770e'}
];
const text = Model.copyDigest('2 commits since v2.8.0', rows);
assert.ok(text.startsWith('2 commits since v2.8.0'), 'the sentence leads');
assert.ok(text.includes('- PR #12 Reduce comment churn (2 commits)'));
assert.ok(text.includes('- restore dock context metrics'));
assert.ok(text.includes('-- your build a81770e'));
"

    check_js "a commit is only listed under the pull request that landed it" "$MODEL" "Model" "
const commits = [
    {hash:'m1',fullHash:'m1',subject:'Merge pull request #2 from x/feat/two',author:'a',date:'today',dateMs:2000,files:[],tags:[],children:[{hash:'c1',subject:'fix: shared'},{hash:'c2',subject:'fix: only two'}],childCount:2},
    {hash:'m0',fullHash:'m0',subject:'Merge pull request #1 from x/feat/one',author:'a',date:'today',dateMs:1000,files:[],tags:[],children:[{hash:'c1',subject:'fix: shared'}],childCount:1}
];
const entries = Model.deriveEntries({versionSummaryMode:false, availableVersions:[], currentVersion:'unknown', commits: commits, installedCommitHash:'zzz'});
const out = Model.historyRows(entries, {limit: 5});
const pulls = out.rows.filter(r => r.kind === 'pull');
assert.strictEqual(pulls.length, 2);
assert.deepStrictEqual(pulls[0].entry.children.map(c => c.hash), ['c1','c2'], 'the newest pull request keeps both');
assert.deepStrictEqual(pulls[1].entry.children, [], 'the older one does not repeat a commit it inherited');
assert.deepStrictEqual(entries[1].children.map(c => c.hash), ['c1'], 'and the entries themselves are untouched');
"

    assert_file_contains "$HISTORY" 'qsTr("Copy digest")' "the digest can be pasted into a bug report"
    assert_file_contains "$ROW" 'qsTr("View PR")' "a pull request links to the PR"
    assert_file_contains "$ROW" 'qsTr("View merge commit")' "and to the merge itself"
    assert_file_contains "$HISTORY" 'qsTr("Today")' "days are named in words"
}

test_the_identity_names_the_build_you_are_on() {
    local commits
    commits="[$(commit a1 'feat: newer'),$(commit a2 'fix: still newer'),$(commit cur 'feat: installed build')]"

    check_js "the installed commit is found by its full hash" "$MODEL" "Model" "
const commits = $commits;
const identity = Model.installedIdentity(commits, 'cur');
assert.strictEqual(identity.short, 'cur');
assert.strictEqual(identity.subject, 'installed build', 'the type prefix is dropped, as in the list');
assert.strictEqual(Model.installedIdentity(commits, 'gone'), null, 'a build that is not in the history reports nothing rather than guessing');
assert.strictEqual(Model.installedIdentity(commits, ''), null);
"

    check_js "a newer row than the installed one is the newest" "$MODEL" "Model" "
const newest = Model.newestIdentity($commits);
assert.strictEqual(newest.short, 'a1', 'the list is newest first, so the first row is the newest build');
assert.strictEqual(newest.subject, 'newer');
"

    check_js "links are built from the full hash" "$MODEL" "Model" "
assert.strictEqual(Model.commitUrl('abc123def'), 'https://github.com/caelestia-kde/caelestia/commit/abc123def');
assert.strictEqual(Model.compareUrl('aaa', 'bbb'), 'https://github.com/caelestia-kde/caelestia/compare/aaa...bbb');
assert.strictEqual(Model.commitUrl(''), '', 'no hash, no link to offer');
assert.strictEqual(Model.compareUrl('aaa', ''), '');
"

    assert_file_contains "$IDENTITY" 'qsTr("You'"'"'re on")' "the card says what the reader is running"
    assert_file_contains "$IDENTITY" 'Tokens.font.mono.small' "and prints the revision like a revision"
    assert_file_contains "$IDENTITY" 'wl-copy' "with a way to copy it"
    assert_file_contains "$IDENTITY" 'UpdateStatus.newestText()' "the newest build is named by the same sentence every surface uses"
    assert_file_contains "$STATUS" 'qsTr("Newest known %1")' "and a failed check says the newest only as last known"
    assert_file_contains "$STATUS" 'committed %1 ago' "the newest build carries when it was made"
    assert_file_contains "$IDENTITY" 'UpdateStatus.checkFreshness()' "how fresh the check is comes from one sentence too"
    assert_file_contains "$STATUS" 'function checkFreshness' "which the service owns"
    assert_file_not_contains "$IDENTITY" 'Timer {' "and no surface keeps its own clock"
    assert_file_not_contains "$HISTORY" 'Timer {' "not even the list"
    assert_file_contains "$STATUS" 'property double now: Date.now()' "the service keeps the one clock"
    assert_file_contains "$IDENTITY" 'UpdateStatus.formatDuration' "relative times come from one formatter"
}

test_the_dev_hero_names_the_newest_build() {
    assert_file_contains "$STATUS" 'qsTr("Newest %1")' "the available card names the build, not just a count"
    assert_file_contains "$STATUS" 'qsTr("Install newest")' "and the action says what it installs"
    assert_file_contains "$STATUS" 'which isn'"'"'t on %2' "a local build names the commit it is running"
    assert_file_not_contains "$STATUS" 'commits ready to install' "the bare count is gone from the dev card"
}

test_the_run_log_names_builds_on_dev() {
    local updater="$REPO_ROOT/src/bin/caelestia-update" lib="$REPO_ROOT/scripts/lib/update-state.sh"
    assert_file_contains "$updater" 'name_builds()' "the updater has one place that names a run"
    assert_file_contains "$updater" 'update_state_build_label' "and it asks the shared helper what to call it"
    assert_file_contains "$lib" 'update_state_build_label()' "which is the one rule for naming a build"
    assert_file_contains "$lib" '"${2:0:7}"' "a channel run prints the short hash it installed"
    assert_file_contains "$REPO_ROOT/update.sh" 'update_state_build_label' "the checkout updater does the same"
    assert_file_not_contains "$REPO_ROOT/update.sh" 'FROM_LABEL="${PREV_REV:0:7}"' \
        "rather than keeping its own copy of the rule"
}

test_the_surfaces_name_the_build() {
    assert_file_contains "$POPOUT" 'identityText' "the popout says which build the reader is on"
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-check-updates" 'CAELESTIA_NEWEST_COMMIT' "the notification learns the newest commit"
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-check-updates" '"$NOTICE_VERSION" "$CAELESTIA_NEWEST_COMMIT"' "and passes it on"
    assert_file_contains "$CHECKER" 'qsTr("%1. Newest: %2")' "which the shell prints"
}
test_release_notes_are_readable_text() {
    check_js "markdown is reduced to lines" "$MODEL" "Model" "
const body = ['## What is Changed', '* install the unit by [me](https://example.com)', '- fixed a crash', '', '# Skipped heading'].join('\n');
assert.strictEqual(Model.formatNotes(body), '• install the unit by me\n• fixed a crash');
assert.strictEqual(Model.formatNotes(body, 1), '• install the unit by me', 'the card caps how much it prints');
assert.strictEqual(Model.formatNotes(''), '');
"
}

test_the_page_previews_the_selected_entry_or_the_newest_release() {
    check_js "the selected entry wins, otherwise the newest available release" "$MODEL" "Model" "
const entries = Model.deriveEntries({versionSummaryMode: true, availableVersions: ['3.0.0','2.0.0','1.0.0'], currentVersion: '2.0.0', commits: [], installedCommitHash: ''});
assert.strictEqual(Model.previewEntry(entries, '3.0.0').label, '3.0.0');
assert.strictEqual(Model.previewEntry(entries, '1.0.0').label, '1.0.0', 'an older selection previews its own notes');
assert.strictEqual(Model.previewEntry(entries, 'gone').label, '3.0.0', 'a stale selection falls back to the update');
assert.strictEqual(Model.entryById(entries, 'gone'), null, 'and the page sees no selection at all');
"

    check_js "a development build has no release to preview" "$MODEL" "Model" "
const entries = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: [], installedCommitHash: ''});
assert.strictEqual(Model.previewEntry(entries, ''), null);
"
}

test_every_entry_field_always_exists() {
    check_js "one shape for both modes" "$MODEL" "Model" "
const fields = ['author','childCount','children','date','dateMs','details','fileCount','files','fullHash','id','isMerge','isRelease','label','prNumber','prTitle','state','subject','tags','title','type','url'];
const releases = Model.deriveEntries({versionSummaryMode: true, availableVersions: ['2.0.0'], currentVersion: '1.0.0', commits: [], installedCommitHash: ''});
const commits = Model.deriveEntries({versionSummaryMode: false, availableVersions: [], currentVersion: 'unknown', commits: [$(commit zz 'chore: x')], installedCommitHash: ''});
for (const entry of [releases[0], commits[0]])
    assert.deepStrictEqual(Object.keys(entry).sort(), fields, 'no caller has to guard for a missing field');
"
}

test_a_failed_check_is_not_reported_as_uptodate() {
    assert_file_contains "$HISTORY_LIB" 'FAIL|None of the update channels exist upstream' \
        "the check has to be able to say it could not reach GitHub"
    assert_file_contains "$CHECKER" 'root.checkError = state.error' \
        "and the page has to read that answer"
    assert_file_contains "$CHECKER" 'if (root.checkError === "")' \
        "only a check that answered may advance lastCheckSuccessMs"
    assert_file_contains "$CHECKER" 'root.lastCheckSuccessMs = Date.now()' \
        "the last success is what the failure notice reports"
}

test_the_check_has_one_owner() {
    # Two implementations of "what is new" drifted apart once already (#565). The shell
    # asks git; the QML only parses what it is told.
    assert_file_not_contains "$CHECKER" 'ls-remote' "the service no longer talks to git itself"
    assert_file_not_contains "$CHECKER" 'for-each-ref' "nor walks refs"
    assert_file_not_contains "$CHECKER" 'rev-list' "nor counts commits"
    assert_file_contains "$CHECKER" 'caelestia-check-updates' "it asks the one script that does"
    assert_file_contains "$HISTORY_LIB" 'update_history_records()' "which owns the record stream"
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-check-updates" 'update_history_records' \
        "and prints it for the shell"
    assert_file_contains "$HISTORY_LIB" 'upstream.git' "behind one clone shared with the timer"
}

test_the_paged_history_is_parsed_like_the_first_page() {
    check_js "a page of commits keeps its files and pull requests" "$RECORDS" "Records" "
const text = [
    'BRANCHES|main,dev',
    'COMMIT\u001faaa\u001faaa\u001ffeat: one\u001fSolanaceae\u001f2025-12-01T10:00:00+00:00\u001fparent',
    'PATH\tshell/modules/bar/Bar.qml',
    'COMMIT\u001fbbb\u001fbbb\u001fMerge pull request #7 from x/feat/two\u001fSolanaceae\u001f2025-12-02T10:00:00+00:00\u001fa b',
    'PRCOUNT\u001fbbb\u001f1',
    'PRCHILD\u001fbbb\u001fccc\u001ffeat: two\u001fSolanaceae',
    'MPATH\tbbb\tshell/modules/dock/Dock.qml',
    'MFILECOUNT\u001fbbb\u001f4',
    'MORE|1'
].join('\n');
const page = Records.parseMore(text);
assert.strictEqual(page.commitCount, 2);
assert.strictEqual(page.commits[0].files.length, 1, 'a plain commit keeps the path it touched');
assert.strictEqual(page.commits[1].isMerge, true);
assert.strictEqual(page.commits[1].childCount, 1, 'the landed commit is counted');
assert.strictEqual(page.commits[1].children[0].subject, 'feat: two');
assert.strictEqual(page.commits[1].fileCount, 4, 'the merge keeps the count of the whole diff');
assert.strictEqual(page.hasMore, true);
"
}

test_a_manual_check_ignores_the_periodic_setting() {
    assert_file_contains "$CHECKER" 'if (!manual && !root.checkingEnabled)' \
        "the setting gates automatic checks only, or the page becomes a dead end"
    assert_file_contains "$PAGE" 'UpdateChecker.checkNow()' "the page asks for a manual check"
    assert_file_contains "$CHECKER" 'function checkInBackground' \
        "and automatic checks have their own entry point"
    assert_file_not_contains "$CHECKER" 'checkUpdates(' "the positional-flag API is gone"
}

test_the_handoff_is_a_state_the_service_owns() {
    assert_file_contains "$CHECKER" 'enum Handoff' "the handoff is one state"
    assert_file_contains "$CHECKER" 'root.probeHandoff();' \
        "a shell that starts during an update has to ask the lock, not assume none"
    assert_file_contains "$CHECKER" 'handoffProbeIntervalMs: 2000' "the probe interval is named"
    assert_file_contains "$CHECKER" 'handoffGraceMs: 10000' "the grace is named"
    assert_file_contains "$CHECKER" 'UpdateChecker.Handoff.Running' "the card says an update is running"
    assert_file_contains "$PAGE" 'UpdateChecker.markHandoff(version)' "the page hands off to the service"
    assert_file_not_contains "$CHECKER" 'wl-copy' "copying a command is a surface's job"
}

test_one_description_for_every_surface() {
    assert_file_contains "$STATUS" 'function describe(selection, launchFailed)' \
        "one function decides what the card says"
    assert_file_contains "$PAGE" 'UpdateStatus.describe(root.selection, root.launchFailed)' \
        "the page renders it"
    assert_file_contains "$POPOUT" 'UpdateStatus.describe(null, false)' "and so does the popout"
    assert_file_contains "$INDICATOR" 'root.status.icon' "and the indicator"
    assert_file_not_contains "$PAGE" 'readonly property string primaryActionText' \
        "the page keeps no second copy of the wording"
    assert_file_not_contains "$CHECKER" 'statusTitle' "nor does the service"
}

test_the_history_is_reachable_by_keyboard_and_expands_in_place() {
    assert_file_contains "$HISTORY" 'qsTr("What changed")' "the section is named for what a reader wants"
    assert_file_contains "$DIVIDER" 'Your build · %1' "and marks where their build sits in the list"
    assert_file_contains "$ROW" 'activeFocusOnTab: root.selectable' "history rows are in the tab order"
    assert_file_contains "$ROW" 'Accessible.role: Accessible.ListItem' "and announce what they are"
    assert_file_contains "$ROW" 'Keys.onPressed' "Enter and Space open a row"
    assert_file_contains "$ROW" 'Math.max(56, rowBody.implicitHeight + 16)' "an opened row grows to the content it gained"
    assert_file_contains "$ROW" 'Column {' "and the column reflows around it"
    assert_file_not_contains "$HISTORY" 'Flickable' "the list scrolls with the page instead of inside it"
    assert_file_not_contains "$HISTORY" 'qsTr("Available")' "no unexplained group heading"
    assert_file_contains "$HISTORY" 'qsTr("Recent commits on %1")' "a build off the channel gets recent history rather than a comparison it cannot make"
}

test_the_rows_do_not_depend_on_the_selection() {
    assert_file_contains "$PAGE" 'entries: root.entries' \
        "the history is handed every entry, which the selection does not touch"
    assert_file_not_contains "$PAGE" 'disclosure(' "the page keeps no second copy of the row model"
    assert_file_contains "$HISTORY" 'expandedId' "opening a row is its own state"
}

test_the_history_rows_are_three_components() {
    # One delegate used to carry a day header, the line marking your build and a whole
    # commit behind a dozen visibility flags. Each row kind is now the thing it draws.
    assert_file_contains "$HISTORY" 'HistoryEntryRow {' "a commit is its own row"
    assert_file_contains "$HISTORY" 'HistoryDivider {' "the line marking your build is its own row"
    assert_file_contains "$HISTORY" 'HistoryDayHeader {' "and the day that groups them is too"
    assert_file_contains "$HISTORY" 'sourceComponent: rowLoader.isDay ? dayHeader : (rowLoader.isEntry ? entryRow : divider)' \
        "and the list picks one by the kind of row it holds"
    assert_file_not_contains "$ROW" 'isDay' "the commit row knows nothing about day headers"
    assert_file_not_contains "$ROW" 'isDivider' "or about the divider"
    assert_file_contains "$DIVIDER" 'required property string label' "a divider carries the label it prints, not a whole entry"
}

test_the_row_offers_its_own_actions() {
    assert_file_contains "$ROW" 'qsTr("Install this commit")' "a newer commit names the install it offers"
    assert_file_contains "$ROW" 'qsTr("View on GitHub")' "and links to the commit itself"
    assert_file_contains "$ROW" 'visible: root.canInstall' "the install only appears where it applies"
    assert_file_contains "$PAGE" 'onInstallRequested: entryId => root.selectEntry(entryId)' \
        "the page turns that into the one decision the hero owns"
    assert_file_contains "$PAGE" 'function selectEntry(entryId)' "and puts the reader back at it"
}

test_the_housekeeping_filter_says_what_it_hides() {
    assert_file_contains "$HISTORY" 'qsTr("Show housekeeping (%1)")' "the filter is named and counted"
    assert_file_contains "$HISTORY" 'qsTr("Show all %1")' "the list control says how much it reveals"
    assert_file_contains "$HISTORY" 'qsTr("Show newest %1")' "and how much it puts back"
}

test_the_settings_say_what_they_do() {
    assert_file_contains "$PAGE" 'text: qsTr("Backup folder")' "the backup it takes is a row in that group"
    assert_file_contains "$PAGE" 'label: qsTr("Update channel")' "and the channel is a setting"
}

test_the_abandoned_in_page_runner_stays_deleted() {
    assert_file_not_contains "$CHECKER" 'function startUpdate' \
        "the runner referenced properties that never existed"
    assert_file_not_contains "$CHECKER" 'updateProgress' "and its progress state is gone"
    assert_file_not_contains "$CHECKER" 'processLineBuffer' "along with its output buffer"
}

test_the_dialogs_share_one_frame() {
    assert_file_contains "$COMMON/NexusDialog.qml" 'property string confirmText' "the frame owns the buttons"
    assert_file_contains "$COMMON/UninstallDialog.qml" 'NexusDialog {' "the uninstaller renders it"
    assert_file_contains "$COMMON/UpdateConfirmDialog.qml" 'NexusDialog {' "and so does the restore confirmation"
    assert_file_not_contains "$COMMON/UninstallDialog.qml" 'Elevation {' "neither keeps its own copy of the chrome"
    assert_file_not_contains "$COMMON/UpdateConfirmDialog.qml" 'Elevation {' "neither keeps its own copy of the chrome"
}

test_update_links_open_the_updates_subpage() {
    assert_file_contains "$POPOUT" 'initialPageIdx: "updates", initialSubPage: "updates"' "the popout opens the Updates page by key"
    assert_file_contains "$INDICATOR" 'initialPageIdx: "updates", initialSubPage: "updates"' "the indicator opens the same page"
    assert_file_contains "$REPO_ROOT/shell/modules/nexus/pages/panels/taskbar/BarUpdates.qml" \
        'goToSubPage(root.updatesPageIdx, "updates")' \
        "the taskbar settings link opens the Updates subpage"
}

test_the_updates_page_index_has_one_lookup() {
    local copies
    copies="$(grep -rl 'indexForKey("updates")' "$REPO_ROOT/shell" | wc -l | tr -d ' ')"
    assert_eq "0" "$copies" "the three copies of the lookup belong to PageRegistry"
    assert_file_contains "$REPO_ROOT/shell/modules/nexus/PageRegistry.qml" 'updatesPageIdx' \
        "which resolves it once"
}

test_the_updates_entry_opens_the_page_without_a_hub() {
    assert_file_contains "$REGISTRY" 'singlePage: true' "the Updates category is a single page"
    assert_file_contains "$REGISTRY" 'const list = [];' \
        "so its stack starts at the page, with no hub in front of it"
    assert_file_contains "$NEXUS_STATE" 'const rootKey = PageCompRegistry.defaultPageForCategory(pageIdx)' \
        "and the entry resolves straight to the page, with no hub in front of it"
}

test_the_page_hands_the_updater_its_arguments_exactly_once() {
    # The arguments already name the program; the terminal's shell script has to exec them
    # as they are. Naming it again passed "caelestia-update" as the branch, which falls back
    # to main and drops the version that was selected.
    assert_file_contains "$LAUNCH" '''const hold = '"'"'"$@"; s=$?''' \
        "the held-open terminal execs the arguments it was given"
    assert_file_not_contains "$LAUNCH" 'caelestia-update "$@"' \
        "and never prefixes them with the program name a second time"
    assert_file_contains "$PAGE" 'Launch.runHeldInTerminal(args)' \
        "the page asks the launcher for that terminal"
}

test_a_channel_pick_only_checks_when_it_changes_the_channel() {
    assert_file_contains "$PAGE" 'if (item.text === UpdateChecker.currentBranch)' \
        "a pick that matches the channel already followed is not a switch"
    assert_file_contains "$PAGE" 'function onCheckingUpdatesChanged' \
        "and the loading state ends when the check it armed finishes"
}

test_the_divider_sits_above_the_rows_content() {
    # The row's own tap area has to sit under the content: declared after it, it covers the
    # action strip and a press on "Install this commit" closes the row instead.
    local mousearea content
    mousearea="$(grep -n 'MouseArea {' "$ROW" | cut -d: -f1 | tail -n 1)"
    content="$(grep -n 'leftMargin: Tokens.padding.largeIncreased' "$ROW" | cut -d: -f1 | tail -n 1)"
    if [[ -z "$mousearea" || -z "$content" ]] || ((mousearea > content)); then
        fail "the row's tap area must be declared before the content it sits under"
    fi
}

test_the_card_says_what_the_update_does() {
    assert_file_contains "$STATUS" 'function footnoteText' "the card states what is kept safe"
    assert_file_contains "$STATUS" 'qsTr("Settings are backed up · undo available")' \
        "a checkout says the settings are backed up"
    assert_file_contains "$STATUS" 'qsTr("Your package manager handles the install")' \
        "a package says who performs the install"
    assert_file_contains "$CHECKER" 'packagedUpdate' "which the checker detects from the install"
}

test_the_outcome_of_a_run_comes_back() {
    assert_file_contains "$PAGE" 'UpdateChecker.clearResult()' "the page can dismiss what the updater recorded"
    assert_file_contains "$CHECKER" 'lastResultStatus' "the card reports it"
    assert_file_contains "$CHECKER" 'parseRecord' "from the record caelestia-update writes"
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-update" 'record last-update' \
        "which the updater writes when it finishes"
    assert_file_contains "$CHECKER" 'announceResult' "and the shell announces it, translated"
    assert_file_not_contains "$REPO_ROOT/src/bin/caelestia-update" 'notify-send' \
        "instead of the updater sending an English notification of its own"
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-update" '"$(date +%s)"' \
        "the record carries when it happened, so it is only announced while it is news"
}

test_a_failed_run_is_reported_as_a_failure() {
    local updater="$REPO_ROOT/src/bin/caelestia-update"

    assert_file_contains "$updater" 'record last-update failed' \
        "the updater records a failure, so the page has something to report"
    assert_file_contains "$updater" 'RECORDING=1' \
        "and only once it owns the run, so a second one cannot overwrite that record"
}

test_the_stored_install_answers_are_honoured_by_every_update_path() {
    local updater="$REPO_ROOT/src/bin/caelestia-update"

    assert_file_contains "$updater" '. "$HOME/.config/caelestia-kde/install.env"' \
        "the updater reads the answers the installer collected"
    assert_file_contains "$REPO_ROOT/update.sh" '. "$HOME/.config/caelestia-kde/install.env"' \
        "as the checkout updater already did"
    assert_file_contains "$REPO_ROOT/scripts/08-build-shell.sh" 'APPLY_LOCKSCREEN' \
        "which is what decides whether the lock screen greeter is installed"
    assert_file_contains "$updater" 'SKIP_SYSTEM_UPDATE' \
        "and that an install which opted out of a system upgrade keeps that answer"
}

test_staging_is_a_separate_step() {
    local updater
    updater="$REPO_ROOT/src/bin/caelestia-update"
    assert_file_contains "$updater" '--stage) STAGE_REQUEST=1' "the updater takes a staging flag"
    assert_file_contains "$updater" 'pacman -Syuw' "which downloads without installing"
    assert_file_not_contains "$PAGE" 'pacman -Syu' "the page never names the package manager itself"
    assert_file_contains "$CHECKER" 'function stageArgs' "and the page reaches it through the checker"
}

test_the_run_reports_its_own_progress() {
    local updater="$REPO_ROOT/src/bin/caelestia-update"

    assert_file_contains "$updater" 'update_state_write_progress' \
        "the updater writes the stage it is in where the shell can read it"
    assert_file_contains "$updater" 'stage 1 6' "and reports the first of its six stages"
    assert_file_contains "$updater" 'clear_progress' "and clears the record when it finishes"

    assert_file_contains "$CHECKER" 'progressFile' "the checker watches that record"
    assert_file_contains "$CHECKER" 'progressFraction' "and turns it into a fraction"
    assert_file_contains "$STATUS" 'flow.progressFraction' "the card carries it"
    assert_file_contains "$HERO" 'status.showProgress === true' "and the hero draws it"
    assert_file_contains "$REPO_ROOT/shell/modules/nexus/common/UpdateProgress.qml" 'Accessible.ProgressBar' \
        "with a progress role a screen reader can follow"
}

test_the_update_runs_without_taking_over_the_screen() {
    # The run restarts the shell by the end, so the pane is what can survive it: the update
    # is launched on its own and its progress read back, not handed to a terminal window.
    assert_file_contains "$PAGE" 'Launch.exec(UpdateChecker.updaterArgs(version))' \
        "the update is started without a terminal"
    assert_file_contains "$PAGE" 'function runInTerminal' "with the terminal kept as the escape hatch"
    assert_file_contains "$STATUS" 'root.action("terminal"' "which the card offers when the run needs watching"
}

test_a_run_the_shell_started_restarts_the_shell() {
    local updater="$REPO_ROOT/src/bin/caelestia-update"

    assert_file_contains "$updater" 'INTERACTIVE=0' "the updater knows whether anyone is watching"
    # A prompt needs a terminal; a run the shell started has none, and the click that
    # started it already answered the only question the prompt would ask.
    assert_file_contains "$updater" '[ "$INTERACTIVE" -eq 0 ] || ask_yes_no' \
        "so an unwatched run restarts the shell instead of waiting for an answer"
    assert_file_contains "$updater" 'NEEDS_LOGOUT=1' "a rebuilt plugin is reported, not acted on"
    assert_file_contains "$updater" '"${NEEDS_LOGOUT:-0}"' "and the record carries it"
    assert_file_contains "$CHECKER" 'lastResultLogout' "which the shell reads back"
    assert_file_contains "$STATUS" 'qsTr("Log out and back in to finish")' "and says so after the restart"
}

test_both_update_paths_make_the_same_restart_decision() {
    local updater="$REPO_ROOT/src/bin/caelestia-update" checkout="$REPO_ROOT/update.sh"

    assert_file_contains "$updater" 'SHELL_CHANGED' "the updater asks whether the update moved the shell"
    assert_file_contains "$checkout" 'shell_changed "$PREV_REV" "$NEW_REV"' "so does the checkout updater"
    assert_file_contains "$checkout" 'record_result ok "$TARGET_LABEL" 0 1' \
        "and it reports the logout the shell should ask for"
    assert_file_contains "$checkout" 'INTERACTIVE' "with the same rule for a run nobody is watching"
    assert_file_contains "$checkout" 'last-update' "and leaves the outcome where the page reads it"
}

test_granted_privileges_need_no_prompt() {
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-update" '/usr/bin/sudo -n true' \
        "privileges that are already granted must not raise a prompt"
}

test_both_updaters_read_the_config_path_the_install_writes() {
    assert_file_contains "$REPO_ROOT/scripts/08-build-shell.sh" \
        '"$HOME/.config/quickshell/caelestia"' \
        "the build records its revision under the directory an install uses"
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-update" \
        'QUICKSHELL_DIR="$HOME/.config/quickshell/caelestia"' \
        "and the updater reads the same path"
    assert_file_contains "$REPO_ROOT/update.sh" \
        'CONFIG_DIR="$HOME/.config/quickshell/caelestia"' \
        "as does the checkout updater"
}

test_a_run_that_never_started_is_reported() {
    assert_file_contains "$PAGE" 'root.awaitingStart = true' "starting an update arms a watchdog"
    assert_file_contains "$PAGE" 'root.launchFailed = true' "which reports a run that never began"
    assert_file_contains "$PAGE" 'UpdateChecker.progressTotal === 0' \
        "and only while nothing has reported a stage"
    assert_file_contains "$STATUS" "qsTr(\"Couldn't start the update\")" "the card names what failed"
    assert_file_contains "$STATUS" 'root.action("terminal"' "and offers the terminal as the way through"
}

test_build_shell_does_not_download_wallpapers() {
    assert_file_not_contains "$REPO_ROOT/scripts/08-build-shell.sh" '03a-wallpapers.sh' \
        "08-build-shell.sh must not invoke 03a-wallpapers.sh"
}

check_checker_output() {
    local message="$1" fixture="$2" script="$3" out dir
    dir="$(new_tmpdir)"
    cat > "$dir/run.cjs" <<'NODE'
const fs = require("fs");
const assert = require("assert");
const source = fs.readFileSync(process.env.RECORDS_FILE, "utf8").replace(/^\.pragma library[^\n]*\n/, "");
const mod = { exports: {} };
new Function("module", "exports", source + "\nmodule.exports = { parse, parseMore };")(mod, mod.exports);

const state = mod.exports.parse(fs.readFileSync(process.env.FIXTURE, "utf8"));
const root = {
    commits: state.commits,
    availableVersions: state.versions,
    hasUpdate: state.hasUpdate,
    versionSummaryMode: state.versionMode,
    pendingCount: state.pendingCount,
    installedCommitHash: state.installedHash,
    error: state.error
};
new Function("root", "assert", process.env.TEST_SCRIPT)(root, assert);
console.log("ok");
NODE
    out="$(RECORDS_FILE="$RECORDS" FIXTURE="$fixture" TEST_SCRIPT="$script" node "$dir/run.cjs" 2>&1)"
    [[ "$out" == "ok" ]] || fail_with_output "$message" "$out"
    rm -rf "$dir"
}

test_release_notes_survive_the_duplicate_release_rows() {
    local dir fixture
    dir="$(new_tmpdir)"
    fixture="$dir/main.txt"
    cat > "$fixture" <<'EOF'
BRANCHES|main,dev
META|2.8.0|2.9.0|2.8.0
VERSION|2.8.0|2.9.0|1
RELEASE_TAG|v2.9.0|2025-12-01T10:00:00+00:00
RELEASE_TAG|v2.8.0|2025-11-01T10:00:00+00:00
META|2.8.0|2.9.0|2.8.0
VERSION|2.8.0|2.9.0|1
RELEASE_JSON|{"tag":"v2.9.0","published":"2025-12-01T10:00:00Z","body":"* added things"}
EOF
    check_checker_output "the row carrying the notes is the one kept" "$fixture" '
assert.strictEqual(root.commits.length, 2, "one row per release");
assert.strictEqual(root.commits[0].subject, "v2.9.0");
assert.strictEqual(root.commits[0].details, "* added things");
assert.strictEqual(root.commits[1].details, "");
assert.deepStrictEqual(root.availableVersions, ["v2.9.0", "v2.8.0"]);
assert.strictEqual(root.hasUpdate, true);
'
    rm -rf "$dir"
}

test_the_release_distance_strips_the_tag_prefix() {
    assert_file_contains "$HISTORY_LIB" 'sub(/^v/, "", tag)' \
        "the tag distance has to compare the normalized version with the tag"
}

test_a_channel_run_keeps_the_restart_truth() {
    assert_file_contains "$STATUS" 'qsTr("Log out and back in to finish")' \
        "a rebuild says the log out is what finishes it"
    assert_file_contains "$STATUS" 'flow.phase === "reload"' \
        "and that state is its own phase"
    assert_file_contains "$STATUS" 'qsTr("Log out now")' "with the action that does it"
}

test_a_stable_update_asks_for_the_release_it_names() {
    assert_file_contains "$CHECKER" 'readonly property string latestTag' \
        "the checker names the tag the card is about"
    assert_file_contains "$PAGE" 'UpdateChecker.latestTag' \
        "and the run asks for that tag instead of the channel head"
}

test_the_staged_download_is_observed() {
    assert_file_not_contains "$CHECKER" 'function markStaged' \
        "the card waits for the record instead of claiming the download"
    assert_file_contains "$CHECKER" 'id: stagedFile' "the staged record is read"
    assert_file_matches "$CHECKER" 'onFileChanged: reload\(\)' \
        "and watched after the download lands"
}

test_the_terminal_fallback_runs_the_command() {
    assert_file_contains "$LAUNCH" '"konsole"' "the fallback still names konsole"
    assert_file_contains "$LAUNCH" '? "--" : "-e"' "the command follows the flag the terminal takes"
    assert_file_contains "$LAUNCH" '[...term, flag, ...command]' "which goes before the command"
    assert_file_not_contains "$LAUNCH" 'list<string> terminalCommand:' \
        "no property shadows the terminalCommand function"
}

test_the_backup_folder_matches_the_install_kind() {
    assert_file_contains "$PAGE" 'readonly property string backupDir' "the page resolves one path"
    assert_file_contains "$PAGE" '"~/.cache/caelestia-kde/backups"' "a package stages under the cache"
    assert_file_contains "$PAGE" '"~/.config/caelestia-update/backups"' "a checkout under the updater directory"
}

test_the_notification_counts_what_the_page_counts() {
    local timer="$REPO_ROOT/src/bin/caelestia-check-updates"
    assert_file_contains "$timer" 'for-each-ref' "the stable channel counts releases"
    assert_file_contains "$timer" 'CAELESTIA_NEWEST' "and names the newest one"
    assert_file_contains "$timer" 'INSTALLED_VERSION' "against the installed version"
    assert_file_contains "$timer" 'notifyPolicy' "the notification policy is honoured"
}

test_a_package_cannot_choose_a_version() {
    assert_file_contains "$PAGE" 'selectable: !UpdateChecker.packagedUpdate' \
        "the history is reference only for a package install"
    assert_file_contains "$HISTORY" 'property bool selectable: true' "and the history honours that"
}

test_the_page_reads_one_phase_model() {
    assert_file_contains "$STATUS" 'UpdateFlow.derive' "the card is derived from the flow model"
    assert_file_contains "$PAGE" 'UpdateHero {' "the hero renders it"
    assert_file_contains "$STATUS" 'card.stages = flow.stages' "the model carries three stages"
    assert_file_not_contains "$PAGE" 'root.status.stepper' "and the five-step row is gone"
    assert_file_contains "$CHECKER" 'readonly property string updateTarget' \
        "the model needs one target to defer and to pin"
    assert_file_contains "$CHECKER" 'localOffBranch' \
        "a build that is not on the channel is reported as one"
}

test_a_release_can_be_held_or_deferred() {
    assert_file_contains "$PAGE" 'GlobalConfig.general.updates.holdDays' "the hold is a setting"
    assert_file_contains "$PAGE" 'holdVariants' "with a picker"
    assert_file_contains "$STATUS" 'root.action("defer"' "and the card can postpone the update"
    assert_file_contains "$CHECKER" 'function deferLater' "the window it puts it off for is decided once"
    assert_file_contains "$PAGE" 'UpdateChecker.deferLater(' "which the page asks for"
    assert_file_contains "$POPOUT" 'UpdateChecker.deferLater()' "and so does the popout"
}

test_a_finished_install_is_checked() {
    local updater="$REPO_ROOT/src/bin/caelestia-update"
    assert_file_exists "$REPO_ROOT/src/bin/caelestia-verify-install" "the self-check is its own helper"
    assert_file_contains "$CHECKER" 'verifyProcess' "the shell runs it at start"
    assert_file_contains "$CHECKER" 'verifyStatus' "and reads what it found"
    assert_file_contains "$updater" 'rollback-point' "the updater records where to return"
    assert_file_contains "$updater" 'rollback_install' "and can go back"
    assert_file_contains "$updater" 'record last-update rolled-back' "reporting that it did"
}

test_updates_are_logged() {
    assert_file_contains "$CHECKER" 'update-log' "the shell reads the log"
    assert_file_contains "$REPO_ROOT/scripts/lib/update-state.sh" 'update_state_log_run' \
        "one helper owns the line the log is made of"
    assert_file_contains "$REPO_ROOT/scripts/lib/update-state.sh" 'update-log' "which writes the log"
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-update" 'log_run' "the updater writes through it"
    assert_file_contains "$REPO_ROOT/update.sh" 'update_state_log_run' "and so does the checkout updater"
}

test_the_revamp_keeps_the_hero_to_one_decision() {
    assert_file_contains "$PAGE" 'UpdateHero {' "the answer is its own component"
    assert_file_contains "$PAGE" 'UpdateNotes {' "what changes is its own component"
    assert_file_contains "$PAGE" 'UpdateRuns {' "recent results are their own component"
    assert_file_contains "$PAGE" 'UpdateDetails {' "and everything technical is behind one disclosure"
    assert_file_contains "$PAGE" 'expanded: root.detailsExpanded' "which starts collapsed"
    assert_file_contains "$DETAILS" 'text: qsTr("Details")' "named plainly"
    assert_file_not_contains "$STATUS" 'updaterArgs(' "the hero never prints a command"
    assert_file_not_contains "$PAGE" 'Undo point 2026' "nor a raw backup directory name"
    assert_file_contains "$STATUS" 'qsTr("Security update")' "security is named, not implied"
}

test_the_progress_is_three_human_stages() {
    assert_file_contains "$PROGRESS" 'download: qsTr("Download")' "download is a stage"
    assert_file_contains "$PROGRESS" 'install: qsTr("Install")' "install is a stage"
    assert_file_contains "$PROGRESS" 'restart: qsTr("Restart")' "restart is a stage"
    assert_file_not_contains "$PROGRESS" 'Verify' "the implementation steps stay off the page"
    assert_file_contains "$NOTES" 'text: root.title' "what changes has a title"
}

test_the_state_fixture_writes_what_the_page_reads() {
    local fixture="$REPO_ROOT/tests/fixtures/update-states.sh" dir
    assert_file_exists "$fixture" "states can be staged by hand for a look at the page"
    dir="$(new_tmpdir)"

    XDG_STATE_HOME="$dir" "$fixture" applying >/dev/null 2>&1
    assert_ne 0 $? "the fixture does nothing without the guard"
    assert_file_missing "$dir/caelestia/progress" "and leaves real state alone"

    XDG_STATE_HOME="$dir" CAELESTIA_UPDATE_FIXTURE=1 "$fixture" applying >/dev/null
    assert_status 0 $? "a run in progress can be staged"
    assert_file_matches "$dir/caelestia/progress" '^[0-9]+\|[0-9]+\|[^|]+\|[0-9]+$' "in the shape the page parses"

    XDG_STATE_HOME="$dir" CAELESTIA_UPDATE_FIXTURE=1 "$fixture" rollback >/dev/null
    assert_file_missing "$dir/caelestia/progress" "a finished run clears the progress file"
    assert_file_matches "$dir/caelestia/last-update" '^rolled-back\|' "and records the rollback"

    XDG_STATE_HOME="$dir" CAELESTIA_UPDATE_FIXTURE=1 "$fixture" clear >/dev/null
    assert_file_missing "$dir/caelestia/last-update" "clearing takes the whole fixture back"
}

test_the_timer_leaves_the_wording_to_the_shell() {
    local timer="$REPO_ROOT/src/bin/caelestia-check-updates"

    assert_file_not_contains "$timer" 'notify-send' "the timer no longer builds the text"
    assert_file_contains "$timer" 'update-notice' "it leaves the counts in a one-shot record"
    assert_file_contains "$CHECKER" 'announcePending' "which the shell announces"
    assert_file_contains "$CHECKER" 'qsTr("Install updates")' "with the action it offers"
}

run_tests
