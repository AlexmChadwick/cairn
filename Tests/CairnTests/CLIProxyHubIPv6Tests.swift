import XCTest
@testable import Cairn

final class CLIProxyHubIPv6Tests: XCTestCase {
    /// The address rules on the host text alone, so no URL parser sits between a literal and the check.
    private func allows(_ literal: String) -> Bool {
        CLIProxyHub.ipv6Words(literal).map(CLIProxyHub.isLocalIPv6) ?? false
    }

    /// The same rules through the URL a user would type. A refusal to parse fails the test, not the run.
    func testTheURLEntryPointAgreesWithTheAddressRules() throws {
        for (literal, expected) in [("::1", true), ("fd7a:115c:a1e0::1", true), ("fe80::1", true), ("::ffff:192.168.1.1", true),
                                    ("fc::1", false), ("2001:db8::1", false), ("::ffff:8.8.8.8", false)] {
            let url = try XCTUnwrap(URL(string: "http://[\(literal)]:8317"), literal)
            XCTAssertEqual(CLIProxyHub.allowsKey(at: url), expected, literal)
        }
    }

    /// Before the fix any host whose text began with `fc` or `fd` passed, so `fc::1` and `fd::1`
    /// (hextets 0x00fc and 0x00fd, public space) were allowed. Those two now fail, and so does every
    /// refused address below that the old prefix test let through by accident.
    func testAPublicAddressWhoseTextStartsWithFcOrFdIsRefused() {
        for literal in ["fc::1", "fd::1", "fc0::1", "fd7::1", "2001:db8::1", "2606:4700::1111"] {
            XCTAssertFalse(allows(literal), literal)
        }
    }

    func testLoopbackLinkLocalAndUniqueLocalAddressesQualify() {
        for literal in ["::1", "0:0:0:0:0:0:0:1", "fe80::1", "fe80:0:0:0:abcd::2", "febf::1", "fc00::1", "fd00::1", "fdff:ffff::1",
                        "fd7a:115c:a1e0::1", "fd7a:115c:a1e0:ab12:4843:cd96:6200:1"] {
            XCTAssertTrue(allows(literal), literal)
        }
    }

    func testAddressesJustOutsideTheLocalRangesAreRefused() {
        for literal in ["::", "::2", "fe00::1", "fec0::1", "ff02::1", "fbff::1", "fe7f::1", "1::1"] {
            XCTAssertFalse(allows(literal), literal)
        }
    }

    func testAnIPv4MappedAddressFollowsTheIPv4Rules() {
        for literal in ["::ffff:192.168.1.1", "::ffff:127.0.0.1", "::ffff:10.0.0.5", "::ffff:100.64.0.1", "::ffff:c0a8:101", "::ffff:7f00:1"] {
            XCTAssertTrue(allows(literal), literal)
        }
        for literal in ["::ffff:8.8.8.8", "::ffff:172.32.0.1", "::ffff:808:808", "::ffff:100.128.0.1", "::fffe:192.168.1.1"] {
            XCTAssertFalse(allows(literal), literal)
        }
    }

    func testIPv6WordsExpandsEveryForm() {
        XCTAssertEqual(CLIProxyHub.ipv6Words("::1"), [0, 0, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(CLIProxyHub.ipv6Words("::"), [0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(CLIProxyHub.ipv6Words("1::"), [1, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(CLIProxyHub.ipv6Words("1:2:3:4:5:6:7:8"), [1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(CLIProxyHub.ipv6Words("1:2:3:4:5:6:7::"), [1, 2, 3, 4, 5, 6, 7, 0])
        XCTAssertEqual(CLIProxyHub.ipv6Words("FE80::ABCD"), [0xfe80, 0, 0, 0, 0, 0, 0, 0xabcd])
        XCTAssertEqual(CLIProxyHub.ipv6Words("fe80::1%en0"), [0xfe80, 0, 0, 0, 0, 0, 0, 1], "a zone id is dropped")
        XCTAssertEqual(CLIProxyHub.ipv6Words("::ffff:192.168.1.1"), [0, 0, 0, 0, 0, 0xffff, 0xc0a8, 0x0101])
        XCTAssertEqual(CLIProxyHub.ipv6Words("::192.168.1.1"), [0, 0, 0, 0, 0, 0, 0xc0a8, 0x0101])
        XCTAssertEqual(CLIProxyHub.ipv6Words("64:ff9b::1.2.3.4"), [0x64, 0xff9b, 0, 0, 0, 0, 0x0102, 0x0304])
        XCTAssertEqual(CLIProxyHub.ipv6Words("1:2:3:4:5:6:1.2.3.4"), [1, 2, 3, 4, 5, 6, 0x0102, 0x0304])
    }

    func testIPv6WordsRejectsWhatIsNotAnAddress() {
        for text in ["", ":", ":::", "1::2::3", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7:8::", "1:2:3:4:5:6:7::8",
                     "12345::1", "g::1", "+1::1", "-1::1", "1:::2", ":1::2", "1::2:", "::ffff:1.2.3", "::ffff:1.2.3.256", "::ffff:1.2.3.4.5",
                     "1:2:3:4:5:6:7:1.2.3.4", "1:2:3:4:5:6::1.2.3.4", "hub.example.com"] {
            XCTAssertNil(CLIProxyHub.ipv6Words(text), text)
        }
    }
}
