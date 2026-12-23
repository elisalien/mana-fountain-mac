import Cocoa
import WebKit
import UniformTypeIdentifiers

// Every format the bundled FFmpeg (with libopenmpt and game-music-emu) can open. Used to scan folders.
let audioExtensions = Set("""
mp3 mp2 mp1 mpa m4a m4b m4r mp4 aac adts wav wave w64 rf64 bwf flac aif aiff aifc caf ogg oga opus spx weba webm mka wma asf wmv xwma
ape wv tta tak ofr mpc mp+ shn dsf dff dts dtshd ac3 eac3 ec3 ac4 thd truehd mlp amr awb 3gp 3ga gsm qcp ra rm ram au snd voc
oma aa3 at3 at9 vqf ast adx hca brstm bfstm bcstm bfwav fsb xma sf iff 8svx svx avr nist sph sds paf pvf ircam sln mov mkv m4v avi flv ts mts
mod xm it s3m mptm stm mtm med okt ult 669 far amf ams dbm digi dmf dsm dtm gdm imf j2b mdl mt2 psm ptm sfx umx mo3 nst wow
nsf nsfe spc gbs gym hes kss sap ay vgm vgz
""".split(whereSeparator: \.isWhitespace).map(String.init))
let chiptunes: Set<String> = ["nsf", "nsfe", "spc", "gbs", "gym", "hes", "kss", "sap", "ay", "vgm", "vgz"]

/// Runs a bundled command-line tool and returns its output, or nil if it failed.
func run(_ tool: String, _ args: [String]) -> Data? {
    let p = Process(), out = Pipe()
    p.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(tool)")
    p.arguments = args; p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return p.terminationStatus == 0 ? data : nil
}

final class SkinWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class PlayerView: WKWebView {
    var onDrop: (([URL]) -> Void)?
    private func urls(_ s: NSDraggingInfo) -> [URL] {
        s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { urls(s).isEmpty ? [] : .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { urls(s).isEmpty ? [] : .copy }
    override func draggingExited(_ s: NSDraggingInfo?) {}
    override func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { let u = urls(s); onDrop?(u); return !u.isEmpty }
}

final class App: NSObject, NSApplicationDelegate, WKURLSchemeHandler, WKScriptMessageHandler, WKNavigationDelegate {
    var window: SkinWindow!, web: PlayerView!
    var files: [Int: URL] = [:], nextID = 1
    var ready = false, waiting: [URL] = [], mouseDown: NSEvent?
    var active = Set<ObjectIdentifier>()
    let probes = OperationQueue()
    let testing = ProcessInfo.processInfo.environment["MANA_SELFTEST"]

    func applicationDidFinishLaunching(_ n: Notification) {
        probes.maxConcurrentOperationCount = 3
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(self, forURLScheme: "mana")
        c.userContentController.add(self, name: "mana")
        c.mediaTypesRequiringUserActionForPlayback = []
        let frame = NSRect(x: 0, y: 0, width: 550, height: 864)
        window = SkinWindow(contentRect: frame, styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Mana Fountain"; window.backgroundColor = .black; window.hasShadow = true; window.isReleasedWhenClosed = false
        web = PlayerView(frame: frame, configuration: c)
        web.autoresizingMask = [.width, .height]; web.navigationDelegate = self
        web.registerForDraggedTypes([.fileURL]); web.onDrop = { [weak self] in self?.add($0, start: true) }
        window.contentView = web; window.center()
        if let o = UserDefaults.standard.array(forKey: "origin") as? [Double], o.count == 2 { window.setFrameTopLeftPoint(NSPoint(x: o[0], y: o[1])) }
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) { window.center() }
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in self?.mouseDown = e; return e }
        buildMenu()
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        web.load(URLRequest(url: URL(string: "mana://app/")!))
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { window.deminiaturize(nil); window.makeKeyAndOrderFront(nil); return true }
    func application(_ a: NSApplication, open urls: [URL]) { if ready { add(urls, start: true) } else { waiting += urls } }
    func applicationWillTerminate(_ n: Notification) { UserDefaults.standard.set([Double(window.frame.minX), Double(window.frame.maxY)], forKey: "origin") }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        ready = true
        if let dir = testing { return selfTest(dir) }
        let saved = (UserDefaults.standard.stringArray(forKey: "playlist") ?? []).map { URL(fileURLWithPath: $0) }
        add(saved.filter { FileManager.default.fileExists(atPath: $0.path) }, start: false)
        add(waiting, start: true); waiting = []
    }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler d: @escaping (WKNavigationActionPolicy) -> Void) {
        d(a.request.url?.scheme == "mana" ? .allow : .cancel)
    }

    // MARK: Playlist files

    func add(_ urls: [URL], start: Bool) {
        var found: [URL] = []
        for u in urls {
            var dir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) else { continue }
            if !dir.boolValue { found.append(u); continue }
            let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            let inside = (e?.allObjects as? [URL] ?? []).filter { audioExtensions.contains($0.pathExtension.lowercased()) }
            found += inside.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
        guard !found.isEmpty else { return }
        var items: [[String: Any]] = [], ids: [(Int, URL)] = []
        for u in found {
            let id = nextID; nextID += 1; files[id] = u; ids.append((id, u))
            let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            items.append(["id": id, "name": u.deletingPathExtension().lastPathComponent, "ext": "." + u.pathExtension.lowercased(), "size": size])
        }
        call("mana.add", items, start)
        for (id, u) in ids { probes.addOperation { let m = self.probe(u); DispatchQueue.main.async { self.call("mana.meta", id, m) } } }
    }
    func call(_ name: String, _ args: Any...) {
        guard let d = try? JSONSerialization.data(withJSONObject: args), let s = String(data: d, encoding: .utf8) else { return }
        web.evaluateJavaScript("\(name)(...\(s)); 0")
    }
    func probe(_ u: URL) -> [String: Any] {
        guard let d = run("ffprobe", ["-v", "error", "-show_format", "-show_streams", "-select_streams", "a:0", "-of", "json", "file:" + u.path]),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        let f = j["format"] as? [String: Any] ?? [:], s = (j["streams"] as? [[String: Any]])?.first ?? [:]
        var m: [String: Any] = [:]
        for src in [s["tags"], f["tags"]] {
            for (k, v) in src as? [String: Any] ?? [:] {
                if let v = v as? String, !v.isEmpty, ["title", "artist"].contains(k.lowercased()) { m[k.lowercased()] = v }
            }
        }
        let number = { (v: Any?) -> Double? in (v as? String).flatMap(Double.init) }
        if chiptunes.contains(u.pathExtension.lowercased()) { m["dur"] = min(180, number(f["duration"]) ?? 180) }
        else if let v = number(f["duration"]) ?? number(s["duration"]), v > 0 { m["dur"] = v }
        if let v = number(s["sample_rate"]) { m["rate"] = v }
        if let v = number(s["bit_rate"]) ?? number(f["bit_rate"]), v >= 1000 { m["kbps"] = Int(v / 1000) }
        return m
    }

    // MARK: mana:// serves the player page and only the files the user added

    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        let key = ObjectIdentifier(task); active.insert(key)
        let parts = task.request.url!.path.split(separator: "/").map(String.init)
        let source = parts.count >= 2 && parts[0] == "file" ? Int(parts[1]).flatMap { files[$0] } : nil
        DispatchQueue.global(qos: .userInitiated).async {
            var data: Data?, mime = "text/html; charset=utf-8"
            if parts.isEmpty { data = try? Data(contentsOf: Bundle.main.url(forResource: "player", withExtension: "html")!) }
            else if let u = source, parts.count == 3 { mime = "audio/flac"; data = self.decode(u) }
            else if let u = source { mime = UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream"; data = try? Data(contentsOf: u, options: .mappedIfSafe) }
            DispatchQueue.main.async {
                guard self.active.remove(key) != nil else { return }
                task.didReceive(HTTPURLResponse(url: task.request.url!, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime, "Content-Length": String(data?.count ?? 0)])!)
                task.didReceive(data ?? Data()); task.didFinish()
            }
        }
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) { active.remove(ObjectIdentifier(task)) }

    /// Decodes any supported format to FLAC, which WebKit plays without loss.
    func decode(_ u: URL) -> Data? {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".flac")
        defer { try? FileManager.default.removeItem(at: out) }
        let limit = chiptunes.contains(u.pathExtension.lowercased()) ? ["-t", "180"] : []   // chiptunes loop forever
        let args = ["-v", "error", "-nostdin", "-y", "-i", "file:" + u.path, "-map", "0:a:0", "-vn"] + limit
            + ["-af", "aformat=sample_fmts=s16|s32:channel_layouts=mono|stereo:sample_rates=44100|48000|88200|96000", "-compression_level", "0", out.path]
        _ = run("ffmpeg", args)   // a damaged end still leaves a playable file
        guard let d = try? Data(contentsOf: out), d.count > 200 else { return nil }
        return d
    }

    // MARK: Messages from the page

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let b = m.body as? [String: Any] else { return }
        if let s = b["size"] as? [Double], s.count == 2 {
            let old = window.frame, new = NSRect(x: old.minX, y: old.maxY - CGFloat(s[1]), width: CGFloat(s[0]), height: CGFloat(s[1]))
            if new != old { window.setFrame(new, display: true) }
        }
        if b["drag"] != nil, let e = mouseDown, NSEvent.pressedMouseButtons & 1 == 1 { window.performDrag(with: e) }
        if b["min"] != nil { window.miniaturize(nil) }
        if b["quit"] != nil { NSApp.terminate(nil) }
        if let k = b["open"] as? String { k == "folder" ? openFolder() : openFiles() }
        if let l = b["list"] as? [Int], testing == nil { UserDefaults.standard.set(l.compactMap { files[$0]?.path }, forKey: "playlist") }
    }
    func panel(folders: Bool) {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = folders; p.canChooseFiles = !folders
        if p.runModal() == .OK { add(p.urls, start: true) }
    }
    @objc func openFiles() { panel(folders: false) }
    @objc func openFolder() { panel(folders: true) }
    @objc func minimize() { window.miniaturize(nil) }
    @objc func toggle() { call("mana.toggle") }
    @objc func nextTrack() { call("mana.next") }
    @objc func prevTrack() { call("mana.prev") }

    func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [(String, Selector?, String, NSEvent.ModifierFlags)]) {
            let top = NSMenuItem(), m = NSMenu(title: title); top.submenu = m; bar.addItem(top)
            for (t, a, k, f) in items { let i = t == "-" ? NSMenuItem.separator() : NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; m.addItem(i) }
        }
        menu("Mana Fountain", [("À propos de Mana Fountain", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []), ("-", nil, "", []),
            ("Masquer Mana Fountain", #selector(NSApplication.hide(_:)), "h", .command), ("Quitter Mana Fountain", #selector(NSApplication.terminate(_:)), "q", .command)])
        menu("Fichier", [("Ouvrir des fichiers…", #selector(openFiles), "o", .command), ("Ouvrir un dossier…", #selector(openFolder), "o", [.command, .shift])])
        menu("Lecture", [("Lecture ou pause", #selector(toggle), "p", .command), ("Piste suivante", #selector(nextTrack), "\u{F703}", .command), ("Piste précédente", #selector(prevTrack), "\u{F702}", .command)])
        menu("Fenêtre", [("Placer dans le Dock", #selector(minimize), "m", .command), ("Fermer", #selector(NSApplication.terminate(_:)), "w", .command)])
        NSApp.mainMenu = bar
    }

    // MARK: Self-test, used by the build: plays every file of a folder and saves a report and a picture

    func selfTest(_ dir: String) {
        add([URL(fileURLWithPath: dir)], start: false)
        let js = """
        const W = ms => new Promise(r => setTimeout(r, ms)), out = []; S.vol = .5; await W(4000);
        for (const t of [...list]) {
          playTrack(t); const a = performance.now(); let top = 0;
          while (performance.now() - a < 9000 && !t.bad && !(audio.currentTime > .8 && top > 0)) { await W(100); if (cur !== t) break; if (audio.currentTime > .2) { analyser.getByteFrequencyData(freq); top = Math.max(top, ...freq); } }
          out.push({ file: t.name + t.ext, ok: cur === t && !t.bad && audio.currentTime > .8 && top > 0, time: audio.currentTime, signal: top, dur: t.dur ?? null, rate: t.rate ?? null, decoded: !!t.pcm });
        }
        playTrack(list[0]); await W(1500);
        return JSON.stringify({ size: [innerWidth, innerHeight, devicePixelRatio], ctx: ctx.state, out }, null, 1);
        """
        web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { r in
            var text: String; switch r { case .success(let v): text = "\(v)"; case .failure(let e): text = "ERROR \(e)" }
            text += "\nwindow \(self.window.frame)\n"
            try? text.write(toFile: "/tmp/mana-report.json", atomically: true, encoding: .utf8)
            self.web.takeSnapshot(with: nil) { image, _ in
                if let t = image?.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: "/tmp/mana-app.png")) }
                exit(0)
            }
        }
    }
}

let delegate = App()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
