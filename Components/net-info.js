.pragma library

// Parses `nmcli -t -e no -f IP4.ADDRESS,IP4.GATEWAY,IP4.DNS dev show <iface>`
// (terse mode, escaping disabled so IPv6 values keep their colons).
// Missing keys are omitted by nmcli, so the first address wins and the rest
// stay empty.
function parseDevShow(text) {
    var ip = ""
    var gateway = ""
    var dns = []
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i]
        var sep = line.indexOf(":")
        if (sep < 0) continue
        var key = line.substring(0, sep)
        var value = line.substring(sep + 1).trim()
        if (key.indexOf("IP4.ADDRESS") === 0) {
            if (ip === "") ip = value.split("/")[0]
        } else if (key === "IP4.GATEWAY") {
            gateway = value
        } else if (key.indexOf("IP4.DNS") === 0) {
            dns.push(value)
        }
    }
    return { ip: ip, gateway: gateway, dns: dns }
}

// Parses `resolvectl dns <iface>` output, e.g.
// "Link 3 (wlp0s20f3): 127.0.0.1:5300 1.1.1.1". Only the requested link's
// servers are returned; other links and an empty list yield [].
function parseResolvectlDns(text, iface) {
    var marker = "(" + String(iface || "") + "):"
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i]
        var at = line.indexOf(marker)
        if (at < 0) continue
        var servers = line.substring(at + marker.length).trim().split(" ")
        var out = []
        for (var j = 0; j < servers.length; j++) {
            if (servers[j] !== "") out.push(servers[j])
        }
        return out
    }
    return []
}

// WiredDevice.linkSpeed is an int in megabits per second; 0/unknown hides it.
function formatLinkSpeed(mbps) {
    var n = Number(mbps)
    if (!isFinite(n) || n <= 0) return ""
    return Math.round(n) + " Mb/s"
}
