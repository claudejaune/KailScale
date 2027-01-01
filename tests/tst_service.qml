import QtTest
import "../plasmoid/contents/ui" as UI

// Service-level tests. test_liveStatus only READS your local tailscale status;
// it never toggles, switches or changes anything.
TestCase {
    id: root
    name: "TailscaleServiceTest"

    UI.TailscaleService {
        id: service
    }

    function test_shellQuote() {
        compare(service.shellQuote("plain"), "'plain'")
        compare(service.shellQuote("a'b"), "'a'\\''b'")
        compare(service.shellQuote(""), "''")
        compare(service.shellQuote(42), "'42'")
    }

    function test_liveStatus() {
        service.refreshIntervalSeconds = 3600
        var start = Date.now()
        service.refresh()
        // Property-form waits: these spin the event loop until the data
        // source delivers, so the assertions below see real CLI output.
        tryCompare(service, "statusReady", true, 10000)
        tryCompare(service, "installed", true, 10000)
        console.log("liveStatus: first status arrived after " + (Date.now() - start) + " ms, state=" + service.statusText)
        verify(Array.isArray(service.peers))
        verify(Array.isArray(service.accounts))
        verify(service.backendState !== "")
        wait(1000) // let the auxiliary exit-node/accounts polls finish
    }
}
