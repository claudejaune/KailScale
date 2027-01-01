// Parsing helpers for the tailscale CLI outputs this widget consumes:
//   tailscale status --json
//   tailscale switch --list --json
//   tailscale exit-node list
//
// Pure functions only: no QML, no processes, no I/O. The same file is loaded
// by node in tests/model.test.js.

function stripTrailingDot(name) {
    var value = String(name || "");
    return value.charAt(value.length - 1) === "." ? value.slice(0, -1) : value;
}

function tailnetIpv4(ips) {
    var result = [];
    var list = ips || [];
    for (var i = 0; i < list.length; i++) {
        var ip = String(list[i] || "");
        if (ip.indexOf("100.") === 0) result.push(ip);
    }
    return result;
}

function tailnetIpv6(ips) {
    var result = [];
    var list = ips || [];
    for (var i = 0; i < list.length; i++) {
        var ip = String(list[i] || "");
        if (/^fd7a:115c:a1e0:/i.test(ip)) result.push(ip);
    }
    return result;
}

function shortDnsName(dnsName) {
    var clean = stripTrailingDot(dnsName);
    if (clean === "") return "";
    return clean.split(".")[0] || clean;
}

// HostName is empty or "localhost" on some daemon versions; fall back to the
// MagicDNS name in that case.
function nodeDisplayName(hostName, dnsName) {
    var host = String(hostName || "");
    if (host !== "" && host.toLowerCase() !== "localhost") return host;
    return shortDnsName(dnsName) || host || "Unknown";
}

function isMullvadName(name) {
    var value = stripTrailingDot(name).toLowerCase();
    var suffix = ".mullvad.ts.net";
    return value.length > suffix.length && value.lastIndexOf(suffix) === value.length - suffix.length;
}

// The address to hand to `tailscale set --exit-node` / `tailscale file send`.
function addressFor(node) {
    if (!node) return "";
    if (node.dnsName) return node.dnsName;
    if (node.hostName) return node.hostName;
    return node.ipv4 && node.ipv4.length > 0 ? node.ipv4[0] : "";
}

function normalizePeer(id, raw) {
    var dns = stripTrailingDot(raw.DNSName);
    var ips = raw.TailscaleIPs || [];
    return {
        id: String(id),
        name: nodeDisplayName(raw.HostName, dns),
        hostName: String(raw.HostName || ""),
        dnsName: dns,
        ipv4: tailnetIpv4(ips),
        ipv6: tailnetIpv6(ips),
        online: raw.Online === true,
        os: String(raw.OS || ""),
        userId: String(raw.UserID || ""),
        active: raw.ExitNode === true,
        canBeExitNode: raw.ExitNodeOption === true && raw.Online === true,
        isMullvad: isMullvadName(dns) || isMullvadName(raw.HostName),
        taildropTarget: typeof raw.TaildropTarget === "number" ? raw.TaildropTarget : 0
    };
}

function byName(a, b) {
    var an = String(a.name || "").toLowerCase();
    var bn = String(b.name || "").toLowerCase();
    return an < bn ? -1 : (an > bn ? 1 : 0);
}

function hasFileSharing(self) {
    var capability = "https://tailscale.com/cap/file-sharing";
    var capMap = self && self.CapMap;
    if (capMap && capMap[capability] !== undefined) return true;
    var capabilities = (self && self.Capabilities) || [];
    for (var i = 0; i < capabilities.length; i++) {
        if (String(capabilities[i]).toLowerCase() === capability) return true;
    }
    return false;
}

// Tailscale itself grades each peer for Taildrop (offline, different owner,
// no peer API). Newer daemons send TaildropTarget; older ones we approximate
// with same-owner.
function canSendToPeer(peer, selfUserId) {
    if (!peer) return false;
    if (peer.taildropTarget !== 0) return peer.taildropTarget === 1;
    return peer.userId !== "" && peer.userId === String(selfUserId || "");
}

function parseStatus(raw) {
    var text = String(raw || "").trim();
    if (text === "") return { ok: true, disconnected: true };

    var data;
    try {
        data = JSON.parse(text);
    } catch (e) {
        return { ok: false, error: "Could not parse tailscale status output" };
    }

    var backend = String(data.BackendState || "Unknown");
    var self = data.Self || {};
    var selfIps = self.TailscaleIPs || data.TailscaleIPs || [];
    var selfIpv4s = tailnetIpv4(selfIps);
    var selfIpv6s = tailnetIpv6(selfIps);

    var peers = [];
    var exitNodes = [];
    var rawPeers = data.Peer || {};
    for (var id in rawPeers) {
        var peer = normalizePeer(id, rawPeers[id] || {});
        // Mullvad exit nodes are not tailnet peers; they come from
        // `tailscale exit-node list` instead.
        if (peer.isMullvad) continue;
        peers.push(peer);
        if (peer.canBeExitNode) exitNodes.push(peer);
    }

    // Reachable machines first, then alphabetical.
    peers.sort(function(a, b) {
        if (a.online !== b.online) return a.online ? -1 : 1;
        return byName(a, b);
    });
    exitNodes.sort(byName);

    return {
        ok: true,
        disconnected: false,
        status: {
            backendState: backend,
            running: backend === "Running",
            needsLogin: backend === "NeedsLogin",
            authUrl: String(data.AuthURL || ""),
            selfName: nodeDisplayName(self.HostName, self.DNSName),
            selfDnsName: stripTrailingDot(self.DNSName),
            selfIp: selfIpv4s.length > 0 ? selfIpv4s[0] : "",
            selfIpv6: selfIpv6s.length > 0 ? selfIpv6s[0] : "",
            selfUserId: String(self.UserID || ""),
            selfOs: String(self.OS || ""),
            fileSharing: hasFileSharing(self),
            peers: peers,
            exitNodes: exitNodes
        }
    };
}

// `tailscale exit-node list` is a fixed-column table. Only Mullvad rows are
// kept: every other exit node is a tailnet peer already present in status.
function parseExitNodeList(raw) {
    var lines = String(raw || "").split(/\r?\n/);
    var header = "";
    var headerAt = -1;
    for (var i = 0; i < lines.length; i++) {
        if (/^\s*IP\s+HOSTNAME\s+COUNTRY\s+CITY\s+STATUS/.test(lines[i])) {
            header = lines[i];
            headerAt = i;
            break;
        }
    }
    if (headerAt < 0) return [];

    var cIp = header.indexOf("IP");
    var cHost = header.indexOf("HOSTNAME");
    var cCountry = header.indexOf("COUNTRY");
    var cCity = header.indexOf("CITY");
    var cStatus = header.indexOf("STATUS");

    function column(line, from, to) {
        if (from < 0 || from >= line.length) return "";
        var end = to < 0 ? line.length : Math.min(to, line.length);
        return line.substring(from, end).trim();
    }

    var nodes = [];
    for (var j = headerAt + 1; j < lines.length; j++) {
        var line = lines[j];
        if (/^\s*$/.test(line) || /^\s*#/.test(line)) continue;
        var host = column(line, cHost, cCountry);
        if (!isMullvadName(host)) continue;
        var country = column(line, cCountry, cCity);
        var city = column(line, cCity, cStatus);
        var status = column(line, cStatus, -1);
        var ip = column(line, cIp, cHost);
        nodes.push({
            id: "mullvad:" + host,
            name: (city !== "" && city !== "Any" ? city + ", " : "") + country,
            hostName: host,
            dnsName: host,
            ipv4: ip !== "" ? [ip] : [],
            ipv6: [],
            online: true,
            os: "mullvad",
            userId: "",
            active: status !== "" && status !== "-",
            canBeExitNode: true,
            isMullvad: true,
            isRegion: false,
            taildropTarget: 0,
            country: country,
            city: city
        });
    }

    nodes.sort(function(a, b) {
        var c = String(a.country).localeCompare(String(b.country));
        return c !== 0 ? c : byName(a, b);
    });
    return nodes;
}

// Collapse Mullvad nodes into one exit-node option per (country, city)
// region. Each option keeps the IP of a node in that region, which is what
// `tailscale set --exit-node` needs.
function mullvadRegions(nodes) {
    var byRegion = {};
    var result = [];
    var list = nodes || [];
    for (var i = 0; i < list.length; i++) {
        var node = list[i] || {};
        var country = String(node.country || "").trim();
        var city = String(node.city || "").trim();
        if (country === "" || city === "" || city === "Any") continue;
        var key = country + "\n" + city;

        if (byRegion[key]) {
            // Several Mullvad nodes can share a region; if any of them is the
            // active exit node, the region option counts as active too.
            if (node.active === true) byRegion[key].active = true;
            continue;
        }

        var option = {};
        for (var field in node) option[field] = node[field];
        option.id = "region:" + key;
        option.name = city + ", " + country;
        option.isRegion = true;
        byRegion[key] = option;
        result.push(option);
    }
    result.sort(function(a, b) {
        var c = String(a.country).localeCompare(String(b.country));
        if (c !== 0) return c;
        return String(a.city).localeCompare(String(b.city));
    });
    return result;
}

function accountLabel(account) {
    if (!account) return "Account";
    if (account.nickname) return account.nickname;
    if (account.tailnet) return account.tailnet;
    if (account.login) return account.login;
    return account.id || "Account";
}

// `tailscale switch --list --json` prints an array of profiles.
function parseAccounts(raw) {
    var empty = { accounts: [], selectedId: "", selectedLabel: "" };
    var text = String(raw || "").trim();
    if (text === "") return empty;

    var parsed;
    try {
        parsed = JSON.parse(text);
    } catch (e) {
        return empty;
    }
    if (!parsed || typeof parsed.length !== "number") return empty;

    var accounts = [];
    var selectedId = "";
    var selectedLabel = "";
    for (var i = 0; i < parsed.length; i++) {
        var rawAccount = parsed[i] || {};
        var account = {
            id: String(rawAccount.id || rawAccount.ID || ""),
            nickname: String(rawAccount.nickname || rawAccount.Nickname || rawAccount.name || rawAccount.Name || ""),
            tailnet: String(rawAccount.tailnet || rawAccount.Tailnet || ""),
            login: String(rawAccount.account || rawAccount.Account || rawAccount.loginName || rawAccount.LoginName || rawAccount.user || rawAccount.User || ""),
            selected: rawAccount.selected === true || rawAccount.Selected === true
        };
        accounts.push(account);
        if (account.selected) {
            selectedId = account.id;
            selectedLabel = accountLabel(account);
        }
    }
    return { accounts: accounts, selectedId: selectedId, selectedLabel: selectedLabel };
}

// Pull the first http(s) URL out of free text (tailscale up prints the login
// link among other output).
function extractUrl(text) {
    var match = String(text || "").match(/https?:\/\/\S+/);
    return match ? match[0] : "";
}

// Kirigami icon name for a peer OS, for the machine list.
function osIconName(os) {
    var value = String(os || "").toLowerCase();
    if (value === "macos" || value === "ios") return "laptop";
    if (value === "android") return "phone";
    return "computer";
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        stripTrailingDot: stripTrailingDot,
        tailnetIpv4: tailnetIpv4,
        tailnetIpv6: tailnetIpv6,
        shortDnsName: shortDnsName,
        nodeDisplayName: nodeDisplayName,
        isMullvadName: isMullvadName,
        addressFor: addressFor,
        normalizePeer: normalizePeer,
        hasFileSharing: hasFileSharing,
        canSendToPeer: canSendToPeer,
        parseStatus: parseStatus,
        parseExitNodeList: parseExitNodeList,
        mullvadRegions: mullvadRegions,
        accountLabel: accountLabel,
        parseAccounts: parseAccounts,
        extractUrl: extractUrl,
        osIconName: osIconName
    };
}
