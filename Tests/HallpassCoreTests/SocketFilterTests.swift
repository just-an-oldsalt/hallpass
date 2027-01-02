import Foundation
import Testing
@testable import HallpassCore

private func cidrList() -> Blocklist {
    Blocklist(list: CompiledList(source: Array("198.51.100.0/24\n".utf8)))
}

@Test func socketAllowsUnlistedIPv4() {
    let filter = SocketFilter(store: BlocklistStore())
    filter.store.replace(cidrList())
    let verdict = filter.decide(address: .v4(0xcb007101), transport: .tcp, direction: .outbound)
    #expect(verdict == .allow)
}

@Test func socketBlocksListedIPv4() {
    let filter = SocketFilter(store: BlocklistStore())
    filter.store.replace(cidrList())
    let ip: IPAddress = .v4(0xc6336407)
    guard case .drop(ip, _) = filter.decide(address: ip, transport: .tcp, direction: .outbound) else {
        Issue.record("expected drop")
        return
    }
    _ = ip
}

@Test func socketIgnoresInbound() {
    let filter = SocketFilter(store: BlocklistStore())
    filter.store.replace(cidrList())
    let ip: IPAddress = .v4(0xc6336407)
    #expect(filter.decide(address: ip, transport: .tcp, direction: .inbound) == .allow)
}

@Test func socketMonitorWouldDrop() {
    let filter = SocketFilter(store: BlocklistStore())
    filter.store.replace(cidrList())
    filter.configure(monitorOnly: true)
    let ip: IPAddress = .v4(0xc6336407)
    guard case .wouldDrop = filter.decide(address: ip, transport: .udp, direction: .outbound) else {
        Issue.record("expected wouldDrop")
        return
    }
    #expect(filter.counters.values.socketWouldBlock == 1)
    #expect(filter.counters.values.socketBlocked == nil)
}

@Test func socketDomainLineDoesNotBlock() {
    let filter = SocketFilter(store: BlocklistStore())
    filter.store.replace(Blocklist(list: CompiledList(source: Array("evil.com\n".utf8))))
    #expect(filter.decide(address: .v4(0xc6336407), transport: .tcp, direction: .outbound) == .allow)
    #expect(filter.counters.values.socketBlocked == nil)
}

@Test func socketEmptyListFailsOpen() {
    let filter = SocketFilter(store: BlocklistStore())
    #expect(filter.decide(address: .v4(0x01020304), transport: .udp, direction: .outbound) == .allow)
}

@Test func socketIPv6IsNotEnforced() {
    let filter = SocketFilter(store: BlocklistStore())
    filter.store.replace(Blocklist(list: CompiledList(source: Array("2001:db8::/32\n198.51.100.7/32\n".utf8))))
    let v6 = IPAddress.parse(Substring("2001:db8::1"))
    #expect(filter.decide(address: v6, transport: .tcp, direction: .outbound) == .allow)
    #expect(filter.decide(address: nil, transport: .tcp, direction: .outbound) == .allow)
    let listed: IPAddress = .v4(0xc6336407)
    #expect(filter.decide(address: listed, transport: .udp, direction: .outbound) == .drop(listed, .feed))
}
