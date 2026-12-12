import QtQuick
import QtTest
import "../../Components/net-info.js" as Net

// nmcli `-t -e no` output and resolvectl fallback parsing.
// Fixtures mirror the local machine (systemd-resolved link DNS) and a plain
// router setup. Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "NetInfo"

    // nmcli -t -e no -f IP4.ADDRESS,IP4.GATEWAY,IP4.DNS dev show wlp0s20f3
    readonly property string nmcliFull:
        "IP4.ADDRESS[1]:192.168.1.42/24\n" +
        "IP4.GATEWAY:192.168.1.1\n" +
        "IP4.DNS[1]:192.168.1.1\n" +
        "IP4.DNS[2]:1.1.1.1\n"

    function test_dev_show_parses_ip_gateway_and_every_dns() {
        compare(Net.parseDevShow(nmcliFull), {
            ip: "192.168.1.42",
            gateway: "192.168.1.1",
            dns: ["192.168.1.1", "1.1.1.1"]
        })
    }

    function test_dev_show_without_dns_returns_empty_list() {
        compare(Net.parseDevShow("IP4.ADDRESS[1]:10.0.0.5/24\nIP4.GATEWAY:10.0.0.1\n"), {
            ip: "10.0.0.5",
            gateway: "10.0.0.1",
            dns: []
        })
    }

    function test_dev_show_first_address_wins() {
        const twoAddresses = "IP4.ADDRESS[1]:192.168.1.42/24\n" +
                             "IP4.ADDRESS[2]:192.168.1.43/24\n"
        compare(Net.parseDevShow(twoAddresses).ip, "192.168.1.42")
    }

    function test_dev_show_ipv6_value_keeps_colons() {
        compare(Net.parseDevShow("IP4.ADDRESS[1]:fe80::1/64\nIP4.GATEWAY:fe80::2\n"), {
            ip: "fe80::1",
            gateway: "fe80::2",
            dns: []
        })
    }

    function test_dev_show_missing_gateway_and_empty_input() {
        compare(Net.parseDevShow("IP4.ADDRESS[1]:172.17.0.2/16\n").gateway, "")
        compare(Net.parseDevShow(""), { ip: "", gateway: "", dns: [] })
        compare(Net.parseDevShow(undefined), { ip: "", gateway: "", dns: [] })
    }

    // resolvectl dns wlp0s20f3
    function test_resolvectl_takes_servers_after_link_marker() {
        compare(Net.parseResolvectlDns("Link 3 (wlp0s20f3): 127.0.0.1:5300\n", "wlp0s20f3"),
                ["127.0.0.1:5300"])
    }

    function test_resolvectl_multiple_servers() {
        compare(Net.parseResolvectlDns("Link 3 (wlp0s20f3): 127.0.0.1:5300 1.1.1.1\n",
                                       "wlp0s20f3"),
                ["127.0.0.1:5300", "1.1.1.1"])
    }

    function test_resolvectl_ignores_other_links_and_empty() {
        compare(Net.parseResolvectlDns("Link 2 (enp0s31f6): 192.168.1.1\n", "wlp0s20f3"), [])
        compare(Net.parseResolvectlDns("Link 3 (wlp0s20f3): \n", "wlp0s20f3"), [])
        compare(Net.parseResolvectlDns("", "wlp0s20f3"), [])
    }

    function test_link_speed_formatting() {
        compare(Net.formatLinkSpeed(1000), "1000 Mb/s")
        compare(Net.formatLinkSpeed(100), "100 Mb/s")
        compare(Net.formatLinkSpeed(0), "")
        compare(Net.formatLinkSpeed(undefined), "")
        compare(Net.formatLinkSpeed(-1), "")
    }
}
