// Adds or removes the "Android USB" entry in System Settings > Network.
// macOS does not offer feth interfaces there by itself, so SCNetworkServiceCreate
// has no interface to work with; the entry is written through SCPreferences.
// Usage (root): netservice add|remove|prefer|yield
//   prefer: put it first in the service order    yield: put it right below Wi-Fi
import Foundation
import SystemConfiguration

let id = "7E7BE4BA-0000-4000-8000-0000FE7B0000"
let name = "Android USB"

func fail(_ what: String) -> Never {
    FileHandle.standardError.write(Data("\(what): \(String(cString: SCErrorString(SCError())))\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 2, ["add", "remove", "prefer", "yield"].contains(CommandLine.arguments[1]) else {
    print("usage: netservice add|remove|prefer|yield"); exit(2)
}
guard let prefs = SCPreferencesCreate(nil, "TetherBar" as CFString, nil) else { fail("open") }
guard SCPreferencesLock(prefs, true) else { fail("lock") }
guard let set = SCNetworkSetCopyCurrent(prefs), let setID = SCNetworkSetGetSetID(set) as String? else { fail("current set") }

let services = (SCNetworkSetCopyServices(set) as? [SCNetworkService]) ?? []
let existing = services.first { SCNetworkServiceGetServiceID($0) as String? == id }

func reorder(first: Bool) {
    let old = (SCNetworkSetGetServiceOrder(set) as? [String]) ?? []
    var order = old.filter { $0 != id }
    let wifi = services.first {
        SCNetworkServiceGetInterface($0).flatMap { SCNetworkInterfaceGetInterfaceType($0) } == kSCNetworkInterfaceTypeIEEE80211
    }.flatMap { SCNetworkServiceGetServiceID($0) as String? }
    let belowWifi = wifi.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? order.count
    order.insert(id, at: first ? 0 : belowWifi)
    if order == old { return }
    guard SCNetworkSetSetServiceOrder(set, order as CFArray) else { fail("order") }
}

if ["prefer", "yield"].contains(CommandLine.arguments[1]) {
    if existing == nil { exit(0) }
    reorder(first: CommandLine.arguments[1] == "prefer")
} else if CommandLine.arguments[1] == "remove" {
    guard let existing else { exit(0) }
    guard SCNetworkServiceRemove(existing) else { fail("remove") }
} else {
    if existing != nil { exit(0) }   // keep whatever the user changed
    let entry: [String: Any] = [
        "UserDefinedName": name,
        "Interface": ["DeviceName": "feth0", "Hardware": "Ethernet", "Type": "Ethernet", "UserDefinedName": name],
        "IPv4": ["ConfigMethod": "DHCP"],
        "IPv6": ["ConfigMethod": "Automatic"],
        "DNS": [String: Any](),
        "Proxies": ["ExceptionsList": ["*.local", "169.254/16"], "FTPPassive": 1] as [String: Any],
    ]
    guard SCPreferencesPathSetValue(prefs, "/NetworkServices/\(id)" as CFString, entry as CFDictionary),
          SCPreferencesPathSetLink(prefs, "/Sets/\(setID)/Network/Service/\(id)" as CFString,
                                   "/NetworkServices/\(id)" as CFString) else { fail("add") }
    reorder(first: true)
}
guard SCPreferencesCommitChanges(prefs) else { fail("commit") }
guard SCPreferencesApplyChanges(prefs) else { fail("apply") }
SCPreferencesUnlock(prefs)
