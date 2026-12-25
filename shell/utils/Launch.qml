pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Images

Singleton {
    id: root

    property bool hasSystemdCat: false
    property bool hasApp2Unit: false
    property bool hasConfiguredTerminal: false
    property bool hasKonsole: false

    readonly property list<string> terminalProgram: root.hasConfiguredTerminal ? GlobalConfig.general.apps.terminal : ["konsole"]
    readonly property bool terminalAvailable: root.hasConfiguredTerminal || root.hasKonsole
    // app2unit 1.5.2 fails to split its built-in APP2UNIT_SLICES default when the variable
    // is unset, warning on every launch (fixed in 1.5.3). Supplying the choices ourselves
    // skips that path; the list is also accepted by older app2unit releases.
    readonly property string app2unitSlices: root.app2unitSlicesOrDefault(Quickshell.env("APP2UNIT_SLICES") || "")

    function app2unitSlicesOrDefault(configured: string): string {
        return configured || "a=app.slice b=background.slice s=session.slice";
    }

    function wrap(command: list<string>): list<string> {
        if (command.length === 0)
            return command;

        if (root.hasApp2Unit) {
            const appName = command[0].split('/').pop();
            const runner = ["env", `APP2UNIT_SLICES=${root.app2unitSlices}`, "app2unit", "-a", appName, "--"];
            if (root.hasSystemdCat)
                return [...runner, "systemd-cat", "--", ...command];
            return [...runner, ...command];
        }

        if (root.hasSystemdCat)
            return ["systemd-run", "--user", "--scope", "--quiet", "systemd-cat", "--", ...command];

        return ["systemd-run", "--user", "--scope", "--quiet", "--", ...command];
    }

    function exec(command: list<string>): void {
        if (command.length > 0)
            Quickshell.execDetached(root.wrap(command));
    }

    function isWebUrl(url: string): bool {
        return /^https?:\/\//i.test(url || "");
    }

    function openUrl(url: string): void {
        if (!root.isWebUrl(url) && !/^mailto:/i.test(url || ""))
            return;

        Qt.openUrlExternally(url);
    }

    /// Whether KDE ships a settings module by this name. Printing, the on-screen
    /// keyboard and the accessibility options stay KDE's to own: the shell gives them a
    /// front door, and says so when the module is missing rather than opening a dead page.
    function kcmAvailable(name: string): bool {
        // Plasma keeps some modules (proxy, for one) in the qwidgets directory.
        const roots = ["/usr/lib/qt6/plugins/plasma/kcms", "/usr/lib64/qt6/plugins/plasma/kcms"];
        const subdirs = ["systemsettings", "systemsettings_qwidgets"];
        return roots.some(root => subdirs.some(sub => IUtils.fileExists(`${root}/${sub}/${name}.so`)));
    }

    function kcm(name: string): void {
        root.exec(["systemsettings", name]);
    }

    function terminalCommand(command: list<string>): list<string> {
        return root.terminalCommandFor([`${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...command]);
    }

    function launchInTerminal(command: list<string>, workingDirectory: string): void {
        Quickshell.execDetached({
            command: root.wrap(root.terminalCommand(command)),
            workingDirectory: workingDirectory
        });
    }

    /// Most terminals take the command after -e, a few only after --; a flag the user configured wins.
    function terminalCommandFor(command: list<string>): list<string> {
        const term = root.terminalProgram;
        if (term.includes("-e") || term.includes("--"))
            return [...term, ...command];
        const exe = (term[0] ?? "").split("/").pop();
        const flag = ["foot", "footclient", "gnome-terminal", "ptyxis", "blackbox"].includes(exe) ? "--" : "-e";
        return [...term, flag, ...command];
    }

    /// Runs a command in a terminal that stays open afterwards, so what it printed can be
    /// read. The updater needs this: it may ask for a password, and it reports progress.
    function runHeldInTerminal(command: list<string>): void {
        const hold = '"$@"; s=$?; printf "\\n[exited with status %s] Press Enter to close..." "$s"; read -r _';
        root.exec(root.terminalCommandFor(["sh", "-c", hold, "sh", ...command]));
    }

    function launchEntry(entry: DesktopEntry): void {
        if (entry.runInTerminal)
            root.launchInTerminal(entry.command, entry.workingDirectory);
        else
            Quickshell.execDetached({
                command: root.wrap(entry.command),
                workingDirectory: entry.workingDirectory
            });
    }

    Process {
        running: true
        command: ["sh", "-c", "command -v systemd-cat >/dev/null 2>&1 && echo cat; command -v app2unit >/dev/null 2>&1 && echo unit"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.hasSystemdCat = text.includes("cat");
                root.hasApp2Unit = text.includes("unit");
            }
        }
    }

    Process {
        running: true
        command: ["bash", "-c", 'command -v "$1" >/dev/null 2>&1 && echo configured; command -v konsole >/dev/null 2>&1 && echo konsole', "--", GlobalConfig.general.apps.terminal[0] || ""]
        stdout: StdioCollector {
            onStreamFinished: {
                root.hasConfiguredTerminal = text.includes("configured");
                root.hasKonsole = text.includes("konsole");
            }
        }
    }
}
