// Unit tests for TailscaleModel.js. Run with: node tests/model.test.js
// All fixtures are synthetic; no real tailnet data is used.
"use strict";

const assert = require("node:assert/strict");
const Model = require("../plasmoid/contents/ui/TailscaleModel.js");

let failures = 0;
function test(name, fn) {
    try {
        fn();
        console.log("ok - " + name);
    } catch (error) {
        failures += 1;
        console.error("FAIL - " + name + "\n  " + error.message);
    }
}

// ---- fixtures -------------------------------------------------------------

const statusJson = JSON.stringify({
    BackendState: "Running",
    AuthURL: "",
    Self: {
        HostName: "test-laptop",
        DNSName: "test-laptop.example.ts.net.",
        TailscaleIPs: ["100.64.0.1", "fd7a:115c:a1e0::1"],
        UserID: "123",
        OS: "linux",
        CapMap: { "https://tailscale.com/cap/file-sharing": [] }
    },
    Peer: {
        peer1: {
            HostName: "alpha",
            DNSName: "alpha.example.ts.net.",
            TailscaleIPs: ["100.64.0.2"],
            Online: true,
            OS: "linux",
            UserID: "123",
            ExitNodeOption: true,
            ExitNode: false,
            TaildropTarget: 1
        },
        peer2: {
            HostName: "beta",
            DNSName: "beta.example.ts.net.",
            TailscaleIPs: ["100.64.0.3", "fd7a:115c:a1e0::3"],
            Online: false,
            OS: "windows",
            UserID: "123",
            ExitNodeOption: true,
            ExitNode: false,
            TaildropTarget: 0
        },
        peer3: {
            HostName: "de-ber-wg-001",
            DNSName: "de-ber-wg-001.mullvad.ts.net.",
            TailscaleIPs: ["100.64.0.99"],
            Online: true,
            OS: "",
            ExitNodeOption: true
        }
    }
});

const W = { ip: 14, host: 30, country: 10, city: 12 };
const tableHeader = "IP".padEnd(W.ip) + "HOSTNAME".padEnd(W.host)
    + "COUNTRY".padEnd(W.country) + "CITY".padEnd(W.city) + "STATUS";
function tableRow(ip, host, country, city, status) {
    return ip.padEnd(W.ip) + host.padEnd(W.host) + country.padEnd(W.country)
        + city.padEnd(W.city) + status;
}
const exitNodeList = [
    tableHeader,
    tableRow("100.64.0.99", "de-ber-wg-001.mullvad.ts.net", "Germany", "Berlin", "-"),
    tableRow("100.64.0.98", "de-ber-wg-002.mullvad.ts.net", "Germany", "Berlin", "Active"),
    tableRow("100.64.0.97", "se-sto-wg-001.mullvad.ts.net", "Sweden", "Stockholm", "-"),
    tableRow("100.64.0.96", "some-peer.example.ts.net", "Norway", "Oslo", "-"),
    ""
].join("\n");

const accountsJson = JSON.stringify([
    { id: "a1", loginName: "one@example.com", tailnet: "one.ts.net", selected: false },
    { id: "a2", nickname: "Home lab", tailnet: "two.ts.net", selected: true }
]);

// ---- string helpers -------------------------------------------------------

test("stripTrailingDot removes exactly one trailing dot", () => {
    assert.equal(Model.stripTrailingDot("host.example.ts.net."), "host.example.ts.net");
    assert.equal(Model.stripTrailingDot("host.example.ts.net"), "host.example.ts.net");
    assert.equal(Model.stripTrailingDot(""), "");
});

test("tailnet IP filters only pick tailnet ranges", () => {
    assert.deepEqual(Model.tailnetIpv4(["100.64.0.1", "192.168.1.1", "100.1.2.3"]), ["100.64.0.1", "100.1.2.3"]);
    assert.deepEqual(Model.tailnetIpv6(["fd7a:115c:a1e0::5", "2001:db8::1"]), ["fd7a:115c:a1e0::5"]);
});

test("nodeDisplayName falls back from localhost to MagicDNS", () => {
    assert.equal(Model.nodeDisplayName("myhost", "myhost.example.ts.net."), "myhost");
    assert.equal(Model.nodeDisplayName("localhost", "myhost.example.ts.net."), "myhost");
    assert.equal(Model.nodeDisplayName("", ""), "Unknown");
});

test("isMullvadName matches only Mullvad hosts", () => {
    assert.equal(Model.isMullvadName("de-ber-wg-001.mullvad.ts.net."), true);
    assert.equal(Model.isMullvadName("peer.example.ts.net"), false);
    assert.equal(Model.isMullvadName("mullvad.ts.net"), false);
});

test("extractUrl finds the first URL in free text", () => {
    assert.equal(Model.extractUrl("To authenticate, visit:\n\thttps://login.tailscale.com/a/abc123\n"), "https://login.tailscale.com/a/abc123");
    assert.equal(Model.extractUrl("no url here"), "");
});

test("osIconName maps operating systems to icon names", () => {
    assert.equal(Model.osIconName("macos"), "laptop");
    assert.equal(Model.osIconName("Android"), "phone");
    assert.equal(Model.osIconName("linux"), "computer");
});

// ---- status parsing -------------------------------------------------------

test("parseStatus reads self, peers and exit nodes", () => {
    const parsed = Model.parseStatus(statusJson);
    assert.equal(parsed.ok, true);
    assert.equal(parsed.disconnected, false);
    const s = parsed.status;
    assert.equal(s.running, true);
    assert.equal(s.needsLogin, false);
    assert.equal(s.selfIp, "100.64.0.1");
    assert.equal(s.selfIpv6, "fd7a:115c:a1e0::1");
    assert.equal(s.selfDnsName, "test-laptop.example.ts.net");
    assert.equal(s.fileSharing, true);

    // The Mullvad peer is filtered out; online machines sort first.
    assert.equal(s.peers.length, 2);
    assert.equal(s.peers[0].name, "alpha");
    assert.equal(s.peers[1].name, "beta");
    assert.equal(s.peers[1].online, false);
    assert.deepEqual(s.peers[1].ipv6, ["fd7a:115c:a1e0::3"]);

    // Only online peers with ExitNodeOption are exit node candidates.
    assert.equal(s.exitNodes.length, 1);
    assert.equal(s.exitNodes[0].name, "alpha");
});

test("parseStatus handles empty, invalid and NeedsLogin output", () => {
    assert.equal(Model.parseStatus("").disconnected, true);
    assert.equal(Model.parseStatus("definitely not json").ok, false);

    const needsLogin = Model.parseStatus(JSON.stringify({
        BackendState: "NeedsLogin",
        AuthURL: "https://login.tailscale.com/a/xyz",
        Self: {}
    }));
    assert.equal(needsLogin.status.needsLogin, true);
    assert.equal(needsLogin.status.running, false);
    assert.equal(needsLogin.status.authUrl, "https://login.tailscale.com/a/xyz");
});

test("addressFor prefers DNS name, then host name, then IP", () => {
    const peer = Model.normalizePeer("p", {
        HostName: "alpha", DNSName: "alpha.example.ts.net.", TailscaleIPs: ["100.64.0.2"]
    });
    assert.equal(Model.addressFor(peer), "alpha.example.ts.net");
    assert.equal(Model.addressFor({ hostName: "alpha", ipv4: ["100.64.0.2"] }), "alpha");
    assert.equal(Model.addressFor({ ipv4: ["100.64.0.2"] }), "100.64.0.2");
    assert.equal(Model.addressFor(null), "");
});

test("canSendToPeer honours TaildropTarget and same-owner fallback", () => {
    assert.equal(Model.canSendToPeer({ taildropTarget: 1, userId: "other" }, "123"), true);
    assert.equal(Model.canSendToPeer({ taildropTarget: 2, userId: "123" }, "123"), false);
    assert.equal(Model.canSendToPeer({ taildropTarget: 0, userId: "123" }, "123"), true);
    assert.equal(Model.canSendToPeer({ taildropTarget: 0, userId: "456" }, "123"), false);
    assert.equal(Model.canSendToPeer(null, "123"), false);
});

// ---- exit node list -------------------------------------------------------

test("parseExitNodeList keeps only Mullvad rows and reads active state", () => {
    const nodes = Model.parseExitNodeList(exitNodeList);
    assert.equal(nodes.length, 3);
    for (const node of nodes) assert.equal(node.isMullvad, true);

    const berlin = nodes.filter(n => n.city === "Berlin");
    assert.equal(berlin.length, 2);
    assert.equal(berlin[0].active, false);
    assert.equal(berlin[1].active, true);
    assert.deepEqual(berlin[0].ipv4, ["100.64.0.99"]);
    assert.equal(nodes[0].country, "Germany"); // sorted by country
});

test("mullvadRegions dedupes by country/city and propagates active", () => {
    const regions = Model.mullvadRegions(Model.parseExitNodeList(exitNodeList));
    assert.equal(regions.length, 2);
    const berlin = regions.find(r => r.city === "Berlin");
    assert.equal(berlin.name, "Berlin, Germany");
    assert.equal(berlin.active, true); // wg-002 is active even though wg-001 is not
    assert.equal(berlin.isRegion, true);
    assert.ok(berlin.ipv4.length > 0);
});

// ---- accounts -------------------------------------------------------------

test("parseAccounts finds the selected profile and labels", () => {
    const parsed = Model.parseAccounts(accountsJson);
    assert.equal(parsed.accounts.length, 2);
    assert.equal(parsed.selectedId, "a2");
    assert.equal(parsed.selectedLabel, "Home lab");
    assert.equal(Model.accountLabel(parsed.accounts[0]), "one.ts.net");
    assert.equal(Model.accountLabel(parsed.accounts[1]), "Home lab");
});

test("parseAccounts survives garbage input", () => {
    assert.deepEqual(Model.parseAccounts("").accounts, []);
    assert.deepEqual(Model.parseAccounts("not json").accounts, []);
    assert.deepEqual(Model.parseAccounts("{}").accounts, []);
});

// ---- summary --------------------------------------------------------------

if (failures > 0) {
    console.error(failures + " test(s) failed");
    process.exit(1);
}
console.log("All model tests passed");
