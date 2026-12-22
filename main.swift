import AppKit
import ServiceManagement

let base = "/Library/Application Support/TetherBar"
let statusFile = "/var/run/tetherbar.status"
let fm = FileManager.default

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    var busy = false

    var installed: Bool { fm.fileExists(atPath: base + "/run.sh") }
    // Uygulamadaki servis dosyaları kurulu olanlardan farklı mı?
    var outdated: Bool {
        guard installed, let r = Bundle.main.resourcePath else { return false }
        return ["run.sh", "bin/tetherkit-cli", "bin/libusb-1.0.0.dylib", "bin/netservice"].contains {
            !fm.contentsEqual(atPath: "\(r)/payload/\($0)", andPath: "\(base)/\($0)")
        }
    }
    func flag(_ n: String) -> Bool { fm.fileExists(atPath: "\(base)/ayar/\(n)") }
    func toggle(_ n: String) {
        let p = "\(base)/ayar/\(n)"
        if fm.fileExists(atPath: p) { try? fm.removeItem(atPath: p) } else { _ = fm.createFile(atPath: p, contents: nil) }
        refresh()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        item.menu = menu
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        refresh()
        if !installed { DispatchQueue.main.async { self.offerInstall() } }
        else if outdated { DispatchQueue.main.async { self.offerUpdate() } }
    }

    // (durum, açıklama, simge)
    func state() -> (String, String, String) {
        if !installed { return ("", "Kurulu değil", "cable.connector.slash") }
        guard let a = try? fm.attributesOfItem(atPath: statusFile), let d = a[.modificationDate] as? Date,
              Date().timeIntervalSince(d) < 60,
              let s = try? String(contentsOfFile: statusFile, encoding: .utf8) else {
            return ("", "Servis yanıt vermiyor", "exclamationmark.triangle")
        }
        let f = s.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|")
        let ip = f.count > 2 ? f[2] : ""
        switch f[0] {
        case "bagli": return (f[0], "Telefondan bağlı (\(ip))", "cable.connector")
        case "baglaniyor": return (f[0], "Bağlanıyor…", "ellipsis.circle")
        case "internetyok": return (f[0], "Telefon bağlı, internet gelmiyor", "exclamationmark.triangle")
        case "duraklatildi": return (f[0], "Duraklatıldı", "cable.connector.slash")
        case "elle": return (f[0], "TetherKit Terminal'de açık, onu kapat", "exclamationmark.triangle")
        default: return (f[0], "Telefon bekleniyor", "cable.connector.slash")
        }
    }

    func refresh() {
        let s = state()
        let img = NSImage(systemSymbolName: s.2, accessibilityDescription: s.1)
            ?? NSImage(systemSymbolName: "iphone", accessibilityDescription: s.1)
        img?.isTemplate = true
        item.button?.image = img
        item.button?.toolTip = "TetherBar: " + s.1
        if let first = menu.items.first, first.tag == 1 { first.title = s.1 }
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        let s = state()
        let head = NSMenuItem(title: s.1, action: nil, keyEquivalent: ""); head.tag = 1; m.addItem(head)
        if s.0 == "bekliyor" {
            m.addItem(NSMenuItem(title: "Kabloyu tak, telefonda USB tethering'i aç", action: nil, keyEquivalent: ""))
        }
        m.addItem(.separator())
        func add(_ t: String, _ a: Selector, on: Bool? = nil) {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self
            if let on { i.state = on ? .on : .off }
            m.addItem(i)
        }
        if installed {
            if outdated { add("Servisi güncelle…", #selector(offerUpdate)) }
            add("Otomatik bağlan", #selector(tAuto), on: !flag("duraklat"))
            add("Bağlanınca Wi-Fi'yi kapat", #selector(tWifi), on: !flag("wifi-acik-kalsin"))
            add("Mac açılınca simgeyi göster", #selector(tLogin), on: SMAppService.mainApp.status == .enabled)
            m.addItem(.separator())
            add("Ağ ayarlarını aç", #selector(openNet))
            add("Günlüğü aç", #selector(openLog))
            add("Servisi kaldır…", #selector(uninstall))
        } else { add("Kur…", #selector(offerInstall)) }
        add("Simgeyi kapat", #selector(quit))
    }

    @objc func tAuto() { toggle("duraklat") }
    @objc func tWifi() { toggle("wifi-acik-kalsin") }
    @objc func tLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { alert("Giriş ayarı değişmedi", error.localizedDescription) }
    }
    @objc func openLog() { NSWorkspace.shared.open([URL(fileURLWithPath: "/var/log/tetherbar.log")],
        withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Console.app"), configuration: NSWorkspace.OpenConfiguration()) }
    @objc func openNet() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!) }
    @objc func quit() { NSApp.terminate(nil) }

    @discardableResult
    func alert(_ t: String, _ b: String, ok: String = "Tamam", cancel: String? = nil) -> Bool {
        let a = NSAlert(); a.messageText = t; a.informativeText = b
        a.addButton(withTitle: ok); if let cancel { a.addButton(withTitle: cancel) }
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }

    // macOS'un kendi yönetici şifresi penceresiyle çalıştırır; şifreyi uygulama görmez
    func admin(_ script: String, _ arg: String, done: @escaping (String?) -> Void) {
        busy = true
        let path = Bundle.main.resourcePath! + "/payload/" + script
        let src = """
        on run argv
          do shell script "/bin/bash " & quoted form of (item 1 of argv) & " " & quoted form of (item 2 of argv) & " 2>&1" with administrator privileges
        end run
        """
        DispatchQueue.global().async {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", src, path, arg]
            let e = Pipe(); p.standardError = e; p.standardOutput = FileHandle.nullDevice
            var err: String?
            do {
                try p.run()
                let d = e.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
                if p.terminationStatus != 0 { err = String(decoding: d, as: UTF8.self) }
            } catch { err = error.localizedDescription }
            DispatchQueue.main.async { self.busy = false; self.refresh(); done(err) }
        }
    }

    @objc func offerInstall() {
        guard !busy else { return }
        guard alert("TetherBar kurulsun mu?",
            "Telefonu kabloyla takıp USB tethering'i açtığında Mac kendiliğinden bağlanır ve Wi-Fi'yi kapatır. Telefon gidince Wi-Fi'yi geri açar.\n\nArka plan servisi için bir kez Mac şifren istenecek.",
            ok: "Kur", cancel: "Vazgeç") else { return }
        admin("install.sh", String(getuid())) { err in
            if let err { if !err.contains("-128") { self.alert("Kurulum olmadı", err) }; return }
            try? SMAppService.mainApp.register()
        }
    }
    @objc func offerUpdate() {
        guard !busy, alert("TetherBar güncellensin mi?",
            "Servisin yeni sürümü hazır. Bağlantı System Settings > Network'te \"Android USB\" adıyla görünecek. Telefon bağlıysa bağlantı birkaç saniye kesilip geri gelir.\n\nMac şifren istenecek.",
            ok: "Güncelle", cancel: "Sonra") else { return }
        admin("install.sh", String(getuid())) { err in
            if let err, !err.contains("-128") { self.alert("Güncelleme olmadı", err) }
        }
    }
    @objc func uninstall() {
        guard !busy, alert("Servis kaldırılsın mı?", "Otomatik bağlanma durur. Sonra TetherBar'ı Uygulamalar'dan silebilirsin.",
                           ok: "Kaldır", cancel: "Vazgeç") else { return }
        admin("uninstall.sh", "") { err in
            if let err { if !err.contains("-128") { self.alert("Kaldırılamadı", err) }; return }
            try? SMAppService.mainApp.unregister()
        }
    }
}

if CommandLine.arguments.contains("--login-status") {
    print(SMAppService.mainApp.status == .enabled ? "enabled" : "disabled"); exit(0)
}
let app = NSApplication.shared
let d = App()
app.delegate = d
app.setActivationPolicy(.accessory)
app.run()
