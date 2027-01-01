import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support
import "TailscaleModel.js" as Model

// Holds all Tailscale state and performs every CLI call.
//
// Plasma QML has no process API of its own, so commands go through the
// "executable" data engine (Plasma5Support.DataSource). That engine takes a
// command *line*, not an argv, and has no stdin — so every argument is
// shell-quoted below and the line is wrapped in `sh -c`. Data arrives in
// onNewData as {"exit code", stdout, stderr}; sources are keyed by their
// command line, hence the unique `# oma-…` suffix on each invocation.
//
// Nothing outside this file runs processes. User-facing actions only ever
// invoke tailscale, xdg-open, wl-copy, kdialog or pkexec, with quoted args.
Item {
    id: root

    property int refreshIntervalSeconds: 30

    // ---- connection state -------------------------------------------------
    property bool installed: false
    property bool cliMissing: false
    property bool statusReady: false
    property bool running: false
    property bool needsLogin: false
    property string backendState: "Unknown"
    property string statusText: "Checking…"
    property string authUrl: ""

    // This device
    property string selfName: ""
    property string selfDnsName: ""
    property string selfIp: ""
    property string selfIpv6: ""
    property string selfUserId: ""
    property string selfOs: ""
    property bool fileSharing: false

    // This device in the same shape as a peer, so it can reuse the exact
    // same copy menu as every other machine.
    readonly property var selfPeer: ({
        name: selfName,
        dnsName: selfDnsName,
        ipv4: selfIp !== "" ? [selfIp] : [],
        ipv6: selfIpv6 !== "" ? [selfIpv6] : []
    })

    // Tailnet
    property var peers: []
    property var tailnetExitNodes: []
    property var mullvadNodes: []
    property var mullvadRegions: []

    // Accounts
    property var accounts: []
    property string selectedAccountId: ""
    property string selectedAccountLabel: ""
    property bool accountsAccessDenied: false
    property string switchingAccountId: ""
    property string settingExitNodeId: ""

    // Feedback
    property string actionStatus: ""
    property string lastError: ""

    // Optimistic on/off: -1 follows the daemon, 0/1 is a click not yet
    // reconciled with a status poll.
    property int desiredState: -1
    readonly property bool active: desiredState === -1 ? running : (desiredState === 1)

    readonly property bool busy: activeActions > 0
    property int activeActions: 0

    // Exit nodes shown without searching: tailnet nodes plus the Mullvad
    // regions currently in use.
    readonly property var activeMullvadRegions: activeRegions()
    readonly property var exitNodeEntries: tailnetExitNodes.concat(activeMullvadRegions)

    function activeRegions() {
        var result = [];
        for (var i = 0; i < mullvadRegions.length; i++) {
            if (mullvadRegions[i].active) result.push(mullvadRegions[i]);
        }
        return result;
    }

    // ---- process runner ---------------------------------------------------
    property int commandSeq: 0
    property var inflight: ({})   // key -> source line
    property var pending: ({})    // source line -> { key, callback }

    function shellQuote(value) {
        return "'" + String(value === undefined || value === null ? "" : value).replace(/'/g, "'\\''") + "'";
    }

    function wrapCommand(inner) {
        var path = 'export PATH="$HOME/.local/bin:$HOME/bin:/usr/local/bin:/usr/bin:/bin:$PATH"; ';
        return "sh -c " + shellQuote(path + inner);
    }

    function argvLine(argv) {
        var parts = [];
        for (var i = 0; i < argv.length; i++) parts.push(shellQuote(argv[i]));
        return wrapCommand(parts.join(" "));
    }

    function isUserAction(key) {
        return ["up", "down", "switch", "exitNode", "operator"].indexOf(key) !== -1;
    }

    // Runs argv and invokes callback(exitCode, stdout, stderr) on completion.
    // Returns false if another command with the same key is still running.
    function run(key, argv, callback) {
        if (inflight[key] !== undefined) return false;
        commandSeq += 1;
        var source = argvLine(argv) + " # oma-" + key + "-" + commandSeq;
        var pendingCopy = pending;
        pendingCopy[source] = { key: key, callback: callback };
        pending = pendingCopy;
        var inflightCopy = inflight;
        inflightCopy[key] = source;
        inflight = inflightCopy;
        if (isUserAction(key)) activeActions += 1;
        execSource.connectSource(source);
        return true;
    }

    // Same, but the command line is built by the caller (pipes, $VAR
    // expansion, file dialogs). Still goes through the same quoting wrapper.
    function runShell(key, inner, callback) {
        if (key !== "" && inflight[key] !== undefined) return false;
        commandSeq += 1;
        var source = wrapCommand(inner) + (key !== "" ? " # oma-" + key + "-" + commandSeq : " # oma-detach-" + commandSeq);
        if (key !== "") {
            var pendingCopy = pending;
            pendingCopy[source] = { key: key, callback: callback };
            pending = pendingCopy;
            var inflightCopy = inflight;
            inflightCopy[key] = source;
            inflight = inflightCopy;
            if (isUserAction(key)) activeActions += 1;
        }
        execSource.connectSource(source);
        return true;
    }

    Plasma5Support.DataSource {
        id: execSource
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            execSource.disconnectSource(source);
            var pendingCopy = root.pending;
            var entry = pendingCopy[source];
            if (entry === undefined) return; // detached fire-and-forget command
            var nextPending = {};
            for (var key in pendingCopy) {
                if (key !== source) nextPending[key] = pendingCopy[key];
            }
            root.pending = nextPending;

            var inflightCopy = root.inflight;
            delete inflightCopy[entry.key];
            root.inflight = inflightCopy;
            if (root.isUserAction(entry.key)) root.activeActions = Math.max(0, root.activeActions - 1);

            entry.callback(Number(data["exit code"]), String(data.stdout || ""), String(data.stderr || ""));
        }
    }

    // ---- polling ----------------------------------------------------------
    property double lastAccountsRefresh: 0

    function refresh() {
        pollStatus();
        if (!installed) return;
        pollExitNodes();
        pollAccounts(false);
    }

    function pollStatus() {
        run("status", ["tailscale", "status", "--json"], function(exitCode, stdout, stderr) {
            root.statusReady = true;
            if (exitCode === 127 || /command not found/i.test(stderr)) {
                root.installed = false;
                root.cliMissing = true;
                root.statusText = "Tailscale CLI not found";
                root.resetConnection();
                return;
            }
            root.installed = true;
            root.cliMissing = false;
            if (exitCode !== 0) {
                // Daemon stopped or unreachable: the CLI itself exists.
                root.resetConnection("Disconnected");
                root.lastError = stderr.trim();
                return;
            }
            var parsed = Model.parseStatus(stdout);
            if (!parsed.ok) {
                root.lastError = parsed.error || "Could not read Tailscale status";
                return;
            }
            if (parsed.disconnected) {
                root.resetConnection("Disconnected");
                return;
            }
            root.applyStatus(parsed.status);
        });
    }

    function pollExitNodes() {
        run("exitNodes", ["tailscale", "exit-node", "list"], function(exitCode, stdout, stderr) {
            if (exitCode !== 0) return; // e.g. daemon stopped; keep previous list
            root.mullvadNodes = Model.parseExitNodeList(stdout);
            root.mullvadRegions = Model.mullvadRegions(root.mullvadNodes);
        });
    }

    function pollAccounts(force) {
        var now = Date.now();
        var due = force === true || root.accounts.length === 0 || (now - root.lastAccountsRefresh) > 60000;
        if (!due) return;
        root.lastAccountsRefresh = now;
        run("accounts", ["tailscale", "switch", "--list", "--json"], function(exitCode, stdout, stderr) {
            if (exitCode !== 0) {
                var combined = stdout + "\n" + stderr;
                root.accountsAccessDenied = /access denied/i.test(combined);
                root.accounts = [];
                return;
            }
            var parsed = Model.parseAccounts(stdout);
            root.accounts = parsed.accounts;
            root.selectedAccountId = parsed.selectedId;
            root.selectedAccountLabel = parsed.selectedLabel;
            root.accountsAccessDenied = false;
        });
    }

    function applyStatus(status) {
        root.backendState = status.backendState;
        root.running = status.running;
        // The daemon caught up with a pending toggle: stop overriding.
        if (root.desiredState !== -1 && status.running === (root.desiredState === 1))
            root.desiredState = -1;
        root.needsLogin = status.needsLogin;
        root.authUrl = status.authUrl;
        root.selfName = status.selfName;
        root.selfDnsName = status.selfDnsName;
        root.selfIp = status.selfIp;
        root.selfIpv6 = status.selfIpv6;
        root.selfUserId = status.selfUserId;
        root.selfOs = status.selfOs;
        root.fileSharing = status.fileSharing;
        root.peers = status.running ? status.peers : [];
        root.tailnetExitNodes = status.running ? status.exitNodes : [];

        if (status.needsLogin) root.statusText = "Needs login";
        else if (status.running) root.statusText = "Connected";
        else if (status.backendState === "Stopped") root.statusText = "Disconnected";
        else root.statusText = status.backendState;
        root.lastError = "";
    }

    function resetConnection(message) {
        root.running = false;
        root.needsLogin = false;
        root.desiredState = -1;
        root.peers = [];
        root.tailnetExitNodes = [];
        root.selfName = "";
        root.selfDnsName = "";
        root.selfIp = "";
        root.selfIpv6 = "";
        root.selfUserId = "";
        root.fileSharing = false;
        if (message !== undefined) root.statusText = message;
    }

    // ---- actions ----------------------------------------------------------
    function toggle() {
        if (!installed) return;
        if (active) down();
        else up();
    }

    function down() {
        root.desiredState = 0;
        run("down", ["tailscale", "down"], function(exitCode, stdout, stderr) {
            root.desiredState = -1;
            if (exitCode !== 0) root.lastError = stderr.trim() || "tailscale down failed";
            root.delayedRefresh.restart();
        });
    }

    function up() {
        if (!installed) return;
        // Already-known login link: straight to the browser, no CLI needed.
        if (root.needsLogin && root.authUrl !== "") {
            openUrl(root.authUrl);
            return;
        }
        root.desiredState = 1;
        root.actionStatus = root.needsLogin ? "Waiting for login link…" : "Turning Tailscale on…";
        // `tailscale up` blocks while a browser login is pending, so bound it
        // and scrape the auth URL out of whatever it printed.
        run("up", ["timeout", "25", "tailscale", "up"], function(exitCode, stdout, stderr) {
            var url = Model.extractUrl(stdout + "\n" + stderr) || (root.needsLogin ? root.authUrl : "");
            if (url !== "") {
                openUrl(url);
            } else if (exitCode !== 0) {
                root.lastError = stderr.trim() || stdout.trim()
                    || (exitCode === 124 ? "Tailscale login link not available" : "tailscale up failed");
            }
            root.desiredState = -1;
            root.actionStatus = "";
            root.delayedRefresh.restart();
        });
    }

    function switchAccount(id) {
        var accountId = String(id || "");
        if (!installed || accountId === "" || accountId === root.selectedAccountId) return;
        root.switchingAccountId = accountId;
        run("switch", ["tailscale", "switch", accountId], function(exitCode, stdout, stderr) {
            root.switchingAccountId = "";
            if (exitCode !== 0) root.lastError = stderr.trim() || "Account switch failed";
            root.lastAccountsRefresh = 0; // force a fresh list on next refresh
            root.delayedRefresh.restart();
        });
    }

    function setExitNode(entry) {
        if (!installed || !running || !entry) return;
        var target = "";
        if (!entry.active) {
            // Mullvad nodes are addressed by anycast IP, tailnet nodes by name.
            target = (entry.isMullvad === true && entry.ipv4.length > 0) ? entry.ipv4[0] : Model.addressFor(entry);
            if (target === "") return;
        }
        root.settingExitNodeId = entry.id;
        run("exitNode", ["tailscale", "set", "--exit-node=" + target], function(exitCode, stdout, stderr) {
            root.settingExitNodeId = "";
            if (exitCode !== 0) root.lastError = stderr.trim() || "Could not set exit node";
            root.delayedRefresh.restart();
        });
    }

    function authorizeOperator() {
        if (!installed) return;
        root.actionStatus = "Waiting for authorization…";
        // $USER must expand in the shell, so this one goes through runShell.
        runShell("operator", 'pkexec tailscale set --operator="$USER"', function(exitCode, stdout, stderr) {
            root.actionStatus = "";
            if (exitCode !== 0) {
                root.lastError = stderr.trim() || "Could not authorize Tailscale operator";
            } else {
                root.accountsAccessDenied = false;
                root.lastAccountsRefresh = 0;
                root.actionStatus = "Tailscale operator authorized";
                root.statusClearTimer.restart();
            }
            root.delayedRefresh.restart();
        });
    }

    function openAdminConsole() {
        openUrl("https://login.tailscale.com/admin/machines");
    }

    function openUrl(url) {
        var target = String(url || "");
        if (target !== "") runShell("", "xdg-open " + shellQuote(target), function() {});
    }

    function copyText(text, message) {
        var value = String(text || "");
        if (value === "") return;
        runShell("", "printf %s " + shellQuote(value) + " | wl-copy", function() {});
        var note = message || "Copied to clipboard";
        runShell("", "notify-send --expire-time=2500 " + shellQuote("KailScale") + " " + shellQuote(note), function() {});
    }

    function copyPeerIp(peer) {
        if (peer && peer.ipv4.length > 0) copyText(peer.ipv4[0], "IPv4 address copied to clipboard");
    }

    function copyPeerIpv6(peer) {
        if (peer && peer.ipv6.length > 0) copyText(peer.ipv6[0], "IPv6 address copied to clipboard");
    }

    function copyPeerName(peer) {
        if (peer) copyText(peer.name, "Name copied to clipboard");
    }

    function copyPeerDns(peer) {
        if (peer && peer.dnsName !== "") copyText(peer.dnsName, "DNS name copied to clipboard");
    }

    function canSendFiles(peer) {
        return fileSharing && running && Model.canSendToPeer(peer, selfUserId);
    }

    function sendFile(peer) {
        if (!canSendFiles(peer)) return;
        var target = Model.addressFor(peer);
        if (target === "") return;
        // kdialog picks the file; the send itself is backgrounded so the data
        // source is released as soon as the dialog closes.
        var inner = 'f=$(kdialog --getopenfilename "$HOME"); '
            + 'if [ -n "$f" ]; then tailscale file send ' + shellQuote(target) + ' "$f" >/dev/null 2>&1 & fi';
        runShell("", inner, function() {});
    }

    // ---- timers -----------------------------------------------------------
    Timer {
        id: pollTimer
        interval: root.refreshIntervalSeconds * 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    // Right after login/boot the daemon may not be up yet; poll quickly for
    // a while so the icon does not stay stale until the regular interval.
    Timer {
        id: startupTimer
        property int ticks: 0
        interval: 2000
        repeat: true
        running: true
        onTriggered: {
            ticks += 1;
            if (root.running || ticks >= 15) startupTimer.running = false;
            else root.refresh();
        }
    }

    Timer {
        id: delayedRefresh
        interval: 600
        repeat: false
        onTriggered: root.refresh()
    }

    Timer {
        id: statusClearTimer
        interval: 2500
        repeat: false
        onTriggered: root.actionStatus = ""
    }
}
