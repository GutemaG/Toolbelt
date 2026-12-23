import Foundation
import Testing
@testable import ToolbeltKit

@Test("Fuzzy matches", arguments: [
    ("vsc", "Visual Studio Code"),
    ("gst", "Ghostty"),
    ("saf", "Safari"),
    ("studio", "Android Studio"),
    ("ÉDGE", "Microsoft Edge"),
])
func fuzzyFinds(_ query: String, name: String) {
    #expect(FuzzyMatch.match(query, in: name) != nil)
}

@Test func fuzzyRejectsOutOfOrder() {
    #expect(FuzzyMatch.match("xq", in: "Safari") == nil)
    #expect(FuzzyMatch.match("ts", in: "Safari") == nil)
}

@Test("Typos still find the app", arguments: [
    ("safsri", "Safari"),     // wrong letter
    ("teelgram", "Telegram"), // extra letter
    ("tlegeram", "Telegram"), // swapped letters
    ("outlpok", "Microsoft Outlook"),
    ("visul studoi", "Visual Studio Code"),
])
func typosFind(_ query: String, name: String) {
    #expect(FuzzyMatch.match(query, in: name)?.tier == 0)
}

@Test func typosHaveLimits() {
    #expect(FuzzyMatch.match("sfr", in: "Mail") == nil)           // three letters must be exact
    #expect(FuzzyMatch.match("sxfxri", in: "Safari") == nil)      // two typos in six letters
    #expect(FuzzyMatch.match("zzzzzz", in: "Telegram") == nil)
    let typo = FuzzyMatch.match("safsri", in: "Safari")!
    let inOrder = FuzzyMatch.match("sfri", in: "Safari")!
    #expect(inOrder > typo)
    let apps = [LaunchCandidate(name: "Safari", path: "/s"), LaunchCandidate(name: "Messages", path: "/m", launchCount: 40)]
    #expect(LauncherRanking.rank(apps, query: "safsri").map(\.name) == ["Safari"])
}

@Test func prefixBeatsFuzzy() {
    let prefix = FuzzyMatch.match("te", in: "Telegram")!
    let word = FuzzyMatch.match("te", in: "Microsoft Teams")!
    let fuzzy = FuzzyMatch.match("te", in: "Ghostty Extra")!
    #expect(prefix > word)
    #expect(word > fuzzy)
}

@Test func rankingUsesMatchThenUsage() {
    let apps = [
        LaunchCandidate(name: "Xcode", path: "/x", launchCount: 1),
        LaunchCandidate(name: "Microsoft Excel", path: "/e", launchCount: 50),
        LaunchCandidate(name: "Xcodes", path: "/xs", launchCount: 9),
    ]
    // Both "Xcode" names start with the query; the one used more wins.
    #expect(LauncherRanking.rank(apps, query: "xc").map(\.name) == ["Xcodes", "Xcode", "Microsoft Excel"])
}

@Test func emptyQueryShowsFrequent() {
    let apps = (0..<12).map { LaunchCandidate(name: "App \($0)", path: "/\($0)", launchCount: $0) }
    let frequent = LauncherRanking.rank(apps, query: "  ")
    #expect(frequent.count == 8)
    #expect(frequent.first?.name == "App 11")
    #expect(!frequent.contains { $0.launchCount == 0 })
}

@Test func linksAreDetected() {
    #expect(ClipRules.isLink("https://apple.com/mac"))
    #expect(ClipRules.isLink("  http://example.org \n"))
    #expect(!ClipRules.isLink("apple.com"))
    #expect(!ClipRules.isLink("see https://apple.com"))
    #expect(!ClipRules.isLink("ftp://files.example.org"))
}

@Test func previewIsOneLine() {
    #expect(ClipRules.preview("  let x = 1\n\n  let y = 2 ") == "let x = 1 let y = 2")
    #expect(ClipRules.preview(String(repeating: "a", count: 300), limit: 10) == "aaaaaaaaaa…")
}

@Test func searchIgnoresCaseAndAccents() {
    #expect(ClipRules.matches("cafe", text: "Meet at the Café"))
    #expect(ClipRules.matches("", text: "anything"))
    #expect(!ClipRules.matches("tea", text: "Meet at the Café"))
}

@Test func secretsAreSkipped() {
    #expect(ClipRules.shouldSkip(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], sourceApp: nil))
    #expect(ClipRules.shouldSkip(types: ["public.utf8-plain-text"], sourceApp: "com.1password.1password"))
    #expect(!ClipRules.shouldSkip(types: ["public.utf8-plain-text"], sourceApp: "com.apple.Safari"))
}

@Test func pruningKeepsPinned() {
    let clips: [(id: Int, isPinned: Bool)] = [(1, false), (2, true), (3, false), (4, false), (5, true)]
    #expect(ClipRules.pruned(clips, limit: 2) == [4])
}

@Test func captureFileNames() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let date = Date(timeIntervalSince1970: 1_793_383_452) // 2026-10-30 18:04:12 UTC
    #expect(CaptureRules.fileName(kind: "Screenshot", date: date, ext: "png", calendar: calendar)
            == "Toolbelt Screenshot 2026-10-30 at 18.04.12.png")
    let folder = URL(fileURLWithPath: "/tmp")
    let taken: Set<String> = ["/tmp/a.png", "/tmp/a 2.png"]
    #expect(CaptureRules.uniqueURL(in: folder, name: "a.png") { taken.contains($0.path) }.lastPathComponent == "a 3.png")
}

@Test func selectionBecomesPixels() {
    // A 100×50 pt box 10 pt from the left and 20 pt from the bottom of a 900 pt tall Retina screen.
    let rect = CaptureRules.pixelRect(selection: CGRect(x: 10, y: 20, width: 100, height: 50), screenHeight: 900, scale: 2)
    #expect(rect == CGRect(x: 20, y: 1660, width: 200, height: 100))
    #expect(CaptureRules.topLeftRect(selection: CGRect(x: 10, y: 20, width: 100, height: 50), screenHeight: 900)
            == CGRect(x: 10, y: 830, width: 100, height: 50))
}

@Test func dragRectIsClipped() {
    let r = CaptureRules.dragRect(from: CGPoint(x: 50, y: 50), to: CGPoint(x: -10, y: 120), in: CGRect(x: 0, y: 0, width: 100, height: 100))
    #expect(r == CGRect(x: 0, y: 50, width: 50, height: 50))
}

@Test func elapsedTime() {
    #expect(CaptureRules.elapsed(65) == "1:05")
    #expect(CaptureRules.elapsed(3723) == "1:02:03")
}

@Test func colorFormats() {
    let orange = RGB(r: 255, g: 128, b: 0)
    #expect(orange.hex == "#FF8000")
    #expect(orange.rgb == "rgb(255, 128, 0)")
    #expect(orange.hsl == "hsl(30, 100%, 50%)")
    #expect(RGB(hex: "#ff8000") == orange)
    #expect(RGB(hex: "nope") == nil)
    #expect(RGB(red: 1, green: 0.5, blue: 0) == orange)
    #expect(RGB(r: 128, g: 128, b: 128).hsl == "hsl(0, 0%, 50%)")
}

@Test func windowPositions() {
    // A 1440×875 visible frame starting 25 pt up (above the Dock).
    let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)
    #expect(WindowPosition.leftHalf.frame(in: screen, current: window) == CGRect(x: 0, y: 25, width: 720, height: 875))
    #expect(WindowPosition.rightHalf.frame(in: screen, current: window) == CGRect(x: 720, y: 25, width: 720, height: 875))
    #expect(WindowPosition.centerThird.frame(in: screen, current: window) == CGRect(x: 480, y: 25, width: 480, height: 875))
    #expect(WindowPosition.maximize.frame(in: screen, current: window) == screen)
    #expect(WindowPosition.center.frame(in: screen, current: window) == CGRect(x: 320, y: 163, width: 800, height: 600))
    // On a 900 pt tall main screen, a frame whose top is at 875 pt sits 25 pt below the top edge (under the menu bar).
    #expect(WindowPosition.axFrame(CGRect(x: 0, y: 25, width: 720, height: 850), mainScreenHeight: 900)
            == CGRect(x: 0, y: 25, width: 720, height: 850))
}

@Test func linksAreCleaned() {
    #expect(LinkCleaner.clean("https://shop.com/item?id=4&utm_source=news&utm_medium=email") == "https://shop.com/item?id=4")
    #expect(LinkCleaner.clean("https://site.com/a?fbclid=XYZ") == "https://site.com/a")
    #expect(LinkCleaner.clean("https://youtu.be/abc?si=123") == "https://youtu.be/abc")
    #expect(LinkCleaner.clean("https://example.com/search?q=si") == nil)
    #expect(LinkCleaner.clean("https://example.com/") == nil)
    #expect(LinkCleaner.clean("not a link?utm_source=x") == nil)
}

@Test func keyCombos() {
    let shot = KeyCombo(keyCode: 21, modifiers: KeyCombo.control | KeyCombo.shift)
    #expect(shot.label == "⌃⇧4")
    #expect(KeyCombo(keyCode: 49, modifiers: KeyCombo.option).label == "⌥Space")
    #expect(KeyCombo(keyCode: 9, modifiers: KeyCombo.command | KeyCombo.shift).label == "⇧⌘V")
    #expect(KeyCombo(encoded: shot.encoded) == shot)
    #expect(KeyCombo(encoded: "nope") == nil)
    #expect(!KeyCombo(keyCode: 0, modifiers: KeyCombo.shift).isUsable)
    #expect(KeyCombo(keyCode: 122, modifiers: 0).isUsable)
}

@Test func timerInput() {
    #expect(TimerRules.parse("12") == 720)
    #expect(TimerRules.parse("12m") == 720)
    #expect(TimerRules.parse("90s") == 90)
    #expect(TimerRules.parse("1h30m") == 5400)
    #expect(TimerRules.parse("1:30") == 90)
    #expect(TimerRules.parse("0") == nil)
    #expect(TimerRules.parse("tea") == nil)
    #expect(TimerRules.parse("5x") == nil)
    #expect(TimerRules.title(5400) == "1 h 30 min")
    #expect(TimerRules.title(45) == "45 s")
    let parts = TimerRules.parts(3725)
    #expect(parts.hours == 1 && parts.minutes == 2 && parts.seconds == 5)
}

@Test func snippetSearch() {
    #expect(SnippetRules.score(query: ";addr", title: "Home address", keyword: ";addr", text: "1 Main St") == 4)
    #expect(SnippetRules.score(query: "home", title: "Home address", keyword: ";addr", text: "1 Main St") == 3)
    #expect(SnippetRules.score(query: "main st", title: "Home address", keyword: "", text: "1 Main St") == 1)
    #expect(SnippetRules.score(query: "zebra", title: "Home address", keyword: "", text: "1 Main St") == nil)
}

@Test func systemGroupsHelpersUnderTheirApp() {
    #expect(SystemRules.appBundle(forExecutable: "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper") == "/Applications/Google Chrome.app")
    #expect(SystemRules.appBundle(forExecutable: "/usr/bin/qemu") == nil)
    let apps = SystemRules.group([
        ProcessUse(path: "/Applications/A.app/Contents/MacOS/A", watts: 0.1, cpu: 5),
        ProcessUse(path: "/Applications/A.app/Contents/Helpers/H.app/Contents/MacOS/H", watts: 0.2, cpu: 10),
        ProcessUse(path: "/usr/local/bin/tool", watts: 0.25, cpu: 1),
    ])
    #expect(apps.map(\.path) == ["/Applications/A.app", "/usr/local/bin/tool"])
    #expect(abs(apps[0].watts - 0.3) < 0.0001 && apps[0].cpu == 15)
    #expect(apps[0].isApp && !apps[1].isApp)
}

@Test func systemAveragesSamples() {
    let a = [AppUse(path: "/A.app", watts: 1, cpu: 10)]
    let b = [AppUse(path: "/A.app", watts: 3, cpu: 30), AppUse(path: "/B.app", watts: 2, cpu: 0)]
    let average = SystemRules.average([a, b])
    #expect(average.map(\.path) == ["/A.app", "/B.app"])
    #expect(average[0].watts == 2 && average[0].cpu == 20 && average[1].watts == 1)
}

@Test func systemNumbers() {
    #expect(SystemRules.cpuLoad(busyBefore: 10, totalBefore: 100, busyAfter: 30, totalAfter: 200) == 0.2)
    #expect(SystemRules.cpuLoad(busyBefore: 10, totalBefore: 100, busyAfter: 10, totalAfter: 100) == nil)
    #expect(SystemRules.memoryUsed(internalPages: 10, purgeablePages: 2, wiredPages: 3, compressedPages: 1, pageSize: 4) == 48)
    #expect(SystemRules.chipTemperature([("PMU tdie1", 40), ("PMU tdie2", 42), ("PMU tdev1", -9200), ("NAND", 30)]) == 41)
    #expect(SystemRules.chipTemperature([("PMU tdev1", -9200)]) == nil)
    #expect(SystemRules.powerText(0.032) == "32 mW")
    #expect(SystemRules.powerText(1.44) == "1.4 W")
    #expect(SystemRules.percentText(0.094) == "9%")
    #expect(SystemRules.memoryText(used: 13_207_024_435, total: 25_769_803_776) == "12.3 of 24 GB")
}

/// A page of random rows, seen through a 100-row window with a fixed header and footer.
private struct ScrollPage {
    var page: [[UInt8]] = []
    let header: [[UInt8]]
    let footer: [[UInt8]]

    init() {
        var seed: UInt64 = 42
        func next() -> UInt8 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return UInt8(truncatingIfNeeded: seed >> 33)
        }
        page = (0..<600).map { _ in (0..<16).map { _ in next() } }
        header = (0..<10).map { _ in [UInt8](repeating: 200, count: 16) }
        footer = (0..<6).map { _ in [UInt8](repeating: 30, count: 16) }
    }

    func frame(at y: Int) -> [[UInt8]] { header + Array(page[y..<(y + 84)]) + footer }
}

@Test func scrollStitchJoinsFramesWithFixedBands() {
    let source = ScrollPage()
    var stitcher = ScrollStitcher(frameHeight: 100)
    var frames: [[[UInt8]]] = []
    for y in [0, 0, 20, 45, 45, 90, 140] {
        let frame = source.frame(at: y)
        switch stitcher.add(frame) {
        case .first, .moved: frames.append(frame)
        case .same, .lost: break
        }
    }
    #expect(frames.count == 5)
    let joined = stitcher.pieces.flatMap { piece in Array(frames[piece.frame][piece.rows]) }
    #expect(joined == source.header + Array(source.page[0..<(140 + 84)]) + source.footer)
    #expect(stitcher.height == joined.count)
}

@Test func scrollStitchReportsSameAndLost() {
    let source = ScrollPage()
    var stitcher = ScrollStitcher(frameHeight: 100)
    #expect(stitcher.add(source.frame(at: 100)) == .first)
    #expect(stitcher.add(source.frame(at: 100)) == .same)
    #expect(stitcher.add(source.frame(at: 300)) == .lost)   // too far: nothing overlaps
    #expect(stitcher.add(source.frame(at: 60)) == .lost)    // scrolled up
    if case .moved(let by, _) = stitcher.add(source.frame(at: 130)) { #expect(by == 30) } else { Issue.record("expected a move") }
}

@Test func scrollStitchIgnoresASmallChangeInPlace() {
    let source = ScrollPage()
    var stitcher = ScrollStitcher(frameHeight: 100)
    _ = stitcher.add(source.frame(at: 50))
    var blink = source.frame(at: 50)
    blink[40] = [UInt8](repeating: 0, count: 16) // a text cursor appears
    #expect(stitcher.add(blink) == .same)
}

@Test("Tool versions", arguments: [
    ("go version go1.22.1 darwin/arm64", nil, "1.22.1"),
    ("rustc 1.77.0 (aedd173a2 2024-03-17)", nil, "1.77.0"),
    ("pip 24.0 from /usr/lib/python3.12/site-packages/pip (python 3.12)", nil, "24.0"),
    ("Docker version 27.0.3, build 7d4bcd8", nil, "27.0.3"),
    ("openjdk version \"21.0.2\" 2024-01-16", nil, "21.0.2"),
    ("swift-driver version: 1.120.5 Apple Swift version 6.2 (swiftlang-6.2.0.1)", "Swift version", "6.2"),
    ("Client Version: v1.30.0\nKustomize Version: v5.0.4", nil, "1.30.0"),
    ("v24.22.0", nil, "24.22.0"),
    ("9.0.100-rc.2.24474.11", nil, "9.0.100-rc.2.24474.11"),
    ("git version 2.39.3 (Apple Git-146)", nil, "2.39.3"),
] as [(String, String?, String)])
func toolVersions(_ output: String, marker: String?, expected: String) {
    #expect(InfoRules.version(in: output, after: marker) == expected)
}

@Test func infoFormatting() {
    #expect(InfoRules.version(in: "command not found") == nil)
    #expect(InfoRules.macOSName(major: 26) == "macOS Tahoe")
    #expect(InfoRules.macOSName(major: 27) == "macOS 27")
    #expect(InfoRules.duration(8 * 60 + 30) == "8 minutes")
    #expect(InfoRules.duration(3600 + 60) == "1 hour, 1 minute")
    #expect(InfoRules.duration(3 * 86400 + 4 * 3600 + 120) == "3 days, 4 hours")
    #expect(InfoRules.clock(minutes: 125) == "2:05")
    #expect(InfoRules.clock(minutes: 65535) == nil)
    #expect(InfoRules.maximumCapacity(fullCharge: 8962, design: 8579) == 100)
    #expect(InfoRules.maximumCapacity(fullCharge: 7000, design: 8579) == 82)
    #expect(InfoRules.batteryCondition("Good", maximumCapacity: 100) == "Normal")
    #expect(InfoRules.batteryCondition(nil, maximumCapacity: 75) == "Service Recommended")
    #expect(InfoRules.signal(rssi: -45) == "Excellent" && InfoRules.signal(rssi: -65) == "Fair" && InfoRules.signal(rssi: -80) == "Weak")
}

@Test func cameraPick() {
    let cameras = ["built-in", "iphone", "usb"]
    #expect(CameraRules.pick(saved: "usb", preferred: "iphone", available: cameras) == "usb")
    #expect(CameraRules.pick(saved: "gone", preferred: "iphone", available: cameras) == "iphone")
    #expect(CameraRules.pick(saved: nil, preferred: nil, available: cameras) == "built-in")
    #expect(CameraRules.pick(saved: "usb", preferred: nil, available: []) == nil)
}

@Test func mixerVolumes() {
    #expect(MixerRules.gain(level: 1, muted: false) == 1)
    #expect(MixerRules.gain(level: 0.5, muted: false) == 0.25)
    #expect(MixerRules.gain(level: 0.8, muted: true) == 0)
    #expect(MixerRules.gain(level: 1.4, muted: false) == 1)
    #expect(!MixerRules.needsTap(level: 1, muted: false))
    #expect(MixerRules.needsTap(level: 0.9, muted: false) && MixerRules.needsTap(level: 1, muted: true))
    #expect(MixerRules.nudge(0.64, by: 0.1) == 0.7 && MixerRules.nudge(0.95, by: 0.1) == 1 && MixerRules.nudge(0.05, by: -0.1) == 0)
    #expect(MixerRules.percent(0.644) == "64%" && MixerRules.percent(2) == "100%")
}

/// Readings of a laptop lying still (gravity on z, a little noise), with
/// knocks: short ringing jolts on z, like a knuckle on the palm rest.
private struct Motion {
    var knocks: [Double] = []
    var strength = 0.08
    var typingAt: [Double] = []
    var length = 2.0
    /// The first sideways push of each knock: + is toward the left edge's side of the sensor, so it reads as right.
    var pushes: [Double] = []

    func run(sensitivity: Double = 0.6, sides: Bool = false, bump: (start: Double, size: Double)? = nil) -> [KnockDetector.Event] {
        var detector = KnockDetector(sensitivity: sensitivity)
        detector.findsSide = sides
        var events: [KnockDetector.Event] = []
        var seed: UInt64 = 7
        for index in 0..<Int(length * 800) {
            let t = Double(index) / 800
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            var z = -1 + (Double(seed >> 40) / Double(1 << 24) - 0.5) * 0.004
            var x = 0.0
            for (index, start) in knocks.enumerated() where t >= start && t < start + 0.06 {
                let age = t - start
                let ring = strength * exp(-age / 0.008) * cos(2 * .pi * 150 * age)
                z += ring
                if pushes.indices.contains(index) { x += pushes[index] * ring }
            }
            if let bump, t >= bump.start, t < bump.start + 0.3 { z += bump.size * sin(.pi * (t - bump.start) / 0.3) }
            let typing = typingAt.contains { t >= $0 && t < $0 + 0.5 }
            if let event = detector.add(time: t, x: x, y: 0, z: z, typing: typing) { events.append(event) }
        }
        return events
    }
}

@Test func knockCounts() {
    #expect(Motion(knocks: [0.5]).run().filter { $0 != .ignored(.weak) }.map(\.count) == [1])
    #expect(Motion(knocks: [0.5, 0.75]).run().map(\.count).contains(2))
    #expect(Motion(knocks: [0.5, 0.7, 0.9]).run().map(\.count).contains(3))
    #expect(!Motion(knocks: [0.5, 1.5]).run().map(\.count).contains(2))
}

@Test func knockIgnoresWhatIsNotAKnock() {
    #expect(Motion().run().isEmpty)
    #expect(Motion(knocks: [0.6], typingAt: [0.3]).run().compactMap(\.count).isEmpty)
    #expect(Motion().run(bump: (0.5, 0.2)).compactMap(\.count).isEmpty)
    let drumming = Motion(knocks: [0.5, 0.6, 0.7, 0.8, 0.9]).run()
    #expect(drumming.contains(.ignored(.burst)) && drumming.compactMap(\.count).isEmpty)
    #expect(!Motion(knocks: [0.5], strength: 0.015).run(sensitivity: 0).map(\.count).contains(1))
}

@Test func knockIgnoresTiltingTheLaptop() {
    var detector = KnockDetector()
    var knocks = 0
    for index in 0..<(6 * 800) {
        let t = Double(index) / 800
        let tilt = min(max(t - 1, 0) / 0.5, 1) * 0.3 // tipped back over half a second, then left there
        if detector.add(time: t, x: tilt, y: 0, z: -(1 - tilt * tilt).squareRoot(), typing: false)?.count != nil { knocks += 1 }
    }
    #expect(knocks == 0)
}

private extension KnockDetector.Event {
    var count: Int? { if case .knocks(let count, _) = self { count } else { nil } }
    var side: KnockSide? { if case .knocks(_, let side) = self { side } else { nil } }
}

@Test func knockSides() {
    #expect(Motion(knocks: [0.5], pushes: [0.5]).run(sides: true).compactMap(\.side) == [.right])
    #expect(Motion(knocks: [0.5], pushes: [-0.5]).run(sides: true).compactMap(\.side) == [.left])
    #expect(Motion(knocks: [0.5, 0.75], pushes: [-0.5, -0.5]).run(sides: true).compactMap(\.count) == [2])
    // Left, then right soon after: two groups, not one of two.
    let split = Motion(knocks: [0.5, 0.75], pushes: [-0.5, 0.5]).run(sides: true)
    #expect(split.compactMap(\.side) == [.left, .right] && split.compactMap(\.count) == [1, 1])
    var inverted = KnockDetector()
    inverted.findsSide = true
    inverted.invertSides = true
    #expect(inverted.invertSides)
}

@Test func knockRules() {
    let preset = KnockPreset.all.first { $0.id == "daily" }!
    let sides = preset.slots(for: .sides)
    #expect(sides.count == 6 && sides["left.2"] == "paste" && sides["right.1"] == "playPause")
    #expect(preset.slots(for: .anywhere) == ["any.1": "copy", "any.2": "paste", "any.3": "undo"])
    let rule = KnockAppRule(id: "com.example", name: "Example", slots: ["left.1": "accept"])
    #expect(KnockRules.action(for: KnockSlot(count: 1, side: .left), slots: sides, rule: rule) == "accept")
    #expect(KnockRules.action(for: KnockSlot(count: 1, side: .right), slots: sides, rule: rule) == "playPause")
    #expect(KnockRules.slot(count: 2, side: .right, layout: .anywhere).key == "any.2")
    #expect(KnockRules.slot(count: 3, side: .right, layout: .sides).title == "3 knocks, right")
    #expect(Set(KnockAppRule.suggested.map(\.rule.id)).count == KnockAppRule.suggested.count)
}

@Test func worldClockFindsCities() {
    let newYork = WorldClockRules.city(named: "New York")!
    #expect(newYork.zone == "America/New_York")
    #expect(WorldClockRules.city(named: "San Francisco")?.zone == "America/Los_Angeles")
    #expect(WorldClockRules.search("new york").first == newYork)
    #expect(WorldClockRules.search("newyork").first == newYork)
    #expect(WorldClockRules.search("tok").first?.name == "Tokyo")
    #expect(WorldClockRules.search("zzzz").isEmpty)
    #expect(WorldClockRules.suggested.count == 10)
    #expect(!WorldClockRules.search("", excluding: [newYork]).contains(newYork))
    #expect(Set(WorldClockRules.catalog.map(\.name)).count == WorldClockRules.catalog.count)
    #expect(WorldCity(id: newYork.id) == newYork)
    #expect(WorldCity(id: "Nowhere/Land|Atlantis") == nil)
    #expect(WorldCity(id: "no bar") == nil)
}

@Test func worldClockWritesTimes() {
    // 2026-01-15 23:30 UTC: winter, so New York is UTC-5 and Tokyo is the next day.
    let date = Date(timeIntervalSince1970: 1_768_519_800)
    let utc = TimeZone(identifier: "UTC")!
    let newYork = WorldCity(name: "New York", zone: "America/New_York")
    let tokyo = WorldCity(name: "Tokyo", zone: "Asia/Tokyo")
    let kolkata = WorldCity(name: "Mumbai", zone: "Asia/Kolkata")
    #expect(WorldClockRules.time(newYork, at: date, locale: Locale(identifier: "en_GB")) == "18:30")
    #expect(WorldClockRules.time(tokyo, at: date, locale: Locale(identifier: "en_GB")) == "08:30")
    func detail(_ city: WorldCity, here: TimeZone) -> String {
        WorldClockRules.detail(city.timeZone, at: date, now: date, here: here)
    }
    #expect(detail(newYork, here: utc) == "Today, -5h")
    #expect(detail(tokyo, here: utc) == "Tomorrow, +9h")
    #expect(detail(kolkata, here: utc) == "Tomorrow, +5h 30m")
    #expect(detail(newYork, here: newYork.timeZone) == "Today")
    #expect(detail(WorldCity(name: "London", zone: "Europe/London"), here: tokyo.timeZone) == "Yesterday, -9h")
    #expect(WorldClockRules.utc(newYork.timeZone, at: date) == "UTC-5")
    #expect(WorldClockRules.utc(kolkata.timeZone, at: date) == "UTC+5:30")
    #expect(WorldClockRules.utc(utc, at: date) == "UTC")
    // Summer moves New York to UTC-4.
    let summer = date.addingTimeInterval(182 * 86_400)
    #expect(WorldClockRules.difference(newYork.timeZone, at: summer, here: utc) == "-4h")
    #expect(WorldClockRules.utc(newYork.timeZone, at: summer) == "UTC-4")
    #expect(WorldClockRules.secondsToNextMinute(Date(timeIntervalSince1970: 120)) == 60)
    #expect(WorldClockRules.secondsToNextMinute(Date(timeIntervalSince1970: 170)) == 10)
}

@Test func worldClockFlags() {
    #expect(WorldCity(name: "New York", zone: "America/New_York").flag == "🇺🇸")
    #expect(WorldCity(name: "Addis Ababa", zone: "Africa/Addis_Ababa").flag == "🇪🇹")
    #expect(WorldCity(name: "Mumbai", zone: "Asia/Kolkata").flag == "🇮🇳")
    #expect(WorldCity(name: "Calcutta", zone: "Asia/Calcutta").flag == "🇮🇳")
    #expect(WorldCity(name: "Kiev", zone: "Europe/Kiev").flag == "🇺🇦")
    #expect(WorldCity(name: "Nowhere", zone: "UTC").flag == "")
    #expect(WorldClockRules.catalog.filter { $0.flag.isEmpty }.isEmpty)
}

@Test func worldClockTimeTravel() {
    // 2026-01-15 23:30 UTC.
    let now = Date(timeIntervalSince1970: 1_768_519_800)
    let utc = TimeZone(identifier: "UTC")!
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    #expect(WorldClockRules.traveled(now: now, by: 0) == now)
    // Off now, it lands on a quarter hour.
    let offQuarter = now.addingTimeInterval(7 * 60)
    #expect(WorldClockRules.traveled(now: offQuarter, by: 3600) == now.addingTimeInterval(3600))
    #expect(WorldClockRules.travelLabel(0) == "Now")
    #expect(WorldClockRules.travelLabel(5.25 * 3600) == "+5h 15m from now")
    #expect(WorldClockRules.travelLabel(-1800) == "-30m from now")
    // Today counts from here and now, so moving the slider past midnight changes it.
    let later = WorldClockRules.traveled(now: now, by: 3600)
    #expect(WorldClockRules.day(utc, at: later, now: now, here: utc) == "Tomorrow")
    #expect(WorldClockRules.day(utc, at: now, now: now, here: utc) == "Today")
    #expect(WorldClockRules.day(tokyo, at: now.addingTimeInterval(24 * 3600), now: now, here: utc) == "In 2 days")
    #expect(WorldClockRules.day(utc, at: now.addingTimeInterval(-48 * 3600), now: now, here: utc) == "2 days ago")
    // The periods cover the whole slider without a gap.
    let segments = WorldClockRules.daySegments(now: now, in: utc)
    #expect(segments.first?.start == 0 && segments.last?.end == 1)
    for (a, b) in zip(segments, segments.dropFirst()) { #expect(a.end == b.start && a.period != b.period) }
    // Each city's band shows its own day: the middle is now, 18:30 in New York and 08:30 in Tokyo.
    func periodNow(_ zone: String) -> DayPeriod? {
        WorldClockRules.daySegments(now: now, in: TimeZone(identifier: zone)!).first { $0.start <= 0.5 && 0.5 < $0.end }?.period
    }
    #expect(periodNow("America/New_York") == .edge)
    #expect(periodNow("Asia/Tokyo") == .edge)
    #expect(periodNow("UTC") == .night)
    #expect(periodNow("Europe/Berlin") == .night)
    #expect(periodNow("Asia/Kolkata") == .night)
    #expect(DayPeriod.at(hour: 9) == .work && DayPeriod.at(hour: 16) == .work)
    #expect(DayPeriod.at(hour: 8) == .edge && DayPeriod.at(hour: 21) == .edge)
    #expect(DayPeriod.at(hour: 22) == .night && DayPeriod.at(hour: 6) == .night)
}

@Test func worldClockMenuStyles() {
    let date = Date(timeIntervalSince1970: 1_768_519_800)
    let city = WorldCity(name: "New York", zone: "America/New_York")
    let gb = Locale(identifier: "en_GB")
    #expect(WorldClockMenuStyle.flagAndTime.text(city, at: date, locale: gb) == "🇺🇸 18:30")
    #expect(WorldClockMenuStyle.flagCityAndTime.text(city, at: date, locale: gb) == "🇺🇸 New York 18:30")
    #expect(WorldClockMenuStyle.cityAndTime.text(city, at: date, locale: gb) == "New York 18:30")
    #expect(WorldClockMenuStyle.timeOnly.text(city, at: date, locale: gb) == "18:30")
    #expect(WorldClockMenuStyle.cityAboveTime.text(city, at: date, locale: gb) == "New York\n18:30")
    // No flag leaves no stray space.
    #expect(WorldClockMenuStyle.flagAndTime.text(WorldCity(name: "Nowhere", zone: "UTC"), at: date, locale: gb) == "23:30")
}

// MARK: Pomodoro

@Test func pomodoroEveryFourthFocusEarnsTheLongBreak() {
    #expect(PomodoroRules.next(after: .focus, completed: 1, rounds: 4) == .shortBreak)
    #expect(PomodoroRules.next(after: .focus, completed: 3, rounds: 4) == .shortBreak)
    #expect(PomodoroRules.next(after: .focus, completed: 4, rounds: 4) == .longBreak)
    #expect(PomodoroRules.next(after: .focus, completed: 8, rounds: 4) == .longBreak)
    #expect(PomodoroRules.next(after: .shortBreak, completed: 1, rounds: 4) == .focus)
    #expect(PomodoroRules.next(after: .longBreak, completed: 4, rounds: 4) == .focus)
}

@Test func pomodoroDotsFillAndStartOver() {
    #expect(PomodoroRules.filledDots(completed: 0, rounds: 4, phase: .focus) == 0)
    #expect(PomodoroRules.filledDots(completed: 3, rounds: 4, phase: .shortBreak) == 3)
    #expect(PomodoroRules.filledDots(completed: 4, rounds: 4, phase: .longBreak) == 4)
    #expect(PomodoroRules.filledDots(completed: 4, rounds: 4, phase: .focus) == 0)
}

@Test func pomodoroProgressStaysInRange() {
    #expect(PomodoroRules.progress(remaining: 1500, length: 1500) == 0)
    #expect(PomodoroRules.progress(remaining: 750, length: 1500) == 0.5)
    #expect(PomodoroRules.progress(remaining: -5, length: 1500) == 1)
    #expect(PomodoroRules.progress(remaining: 5, length: 0) == 0)
}

// MARK: Calendar

private func gregorian(firstWeekday: Int) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.locale = Locale(identifier: "en_US")
    calendar.firstWeekday = firstWeekday
    return calendar
}

@Test func calendarMonthStartsOnTheFirstWeekday() {
    // November 2026 begins on a Sunday.
    let date = ISO8601DateFormatter().date(from: "2026-11-15T12:00:00Z")!
    let sunday = gregorian(firstWeekday: 1)
    let days = CalendarRules.monthDays(containing: date, calendar: sunday)
    #expect(days.count == 42)
    #expect(sunday.component(.day, from: days[0]) == 1)
    #expect(sunday.component(.weekday, from: days[0]) == 1)
    let monday = gregorian(firstWeekday: 2)
    let mondays = CalendarRules.monthDays(containing: date, calendar: monday)
    #expect(monday.component(.weekday, from: mondays[0]) == 2)
    #expect(monday.component(.day, from: mondays[0]) == 26) // the end of October
    #expect(monday.component(.day, from: mondays[6]) == 1)
}

@Test func calendarTrimsWeeksOfOnlyTheNextMonth() {
    let sunday = gregorian(firstWeekday: 1)
    // November 2026 ends in its fifth row; February 2026 fills exactly four.
    let november = ISO8601DateFormatter().date(from: "2026-11-15T12:00:00Z")!
    #expect(CalendarRules.trimmed(CalendarRules.monthDays(containing: november, calendar: sunday), toMonthOf: november, calendar: sunday).count == 35)
    let february = ISO8601DateFormatter().date(from: "2026-02-15T12:00:00Z")!
    #expect(CalendarRules.trimmed(CalendarRules.monthDays(containing: february, calendar: sunday), toMonthOf: february, calendar: sunday).count == 28)
    // August 2026 starts on a Saturday and needs all six.
    let august = ISO8601DateFormatter().date(from: "2026-08-15T12:00:00Z")!
    #expect(CalendarRules.trimmed(CalendarRules.monthDays(containing: august, calendar: sunday), toMonthOf: august, calendar: sunday).count == 42)
}

@Test func calendarWeekdayLettersFollowTheFirstWeekday() {
    #expect(CalendarRules.weekdayLetters(calendar: gregorian(firstWeekday: 1)) == ["S", "M", "T", "W", "T", "F", "S"])
    #expect(CalendarRules.weekdayLetters(calendar: gregorian(firstWeekday: 2)) == ["M", "T", "W", "T", "F", "S", "S"])
}

@Test func calendarFindsMeetingLinksOnly() {
    #expect(CalendarRules.meetingLink(in: [nil, "Join https://us02web.zoom.us/j/123?pwd=x now"])?.host() == "us02web.zoom.us")
    #expect(CalendarRules.meetingLink(in: ["https://meet.google.com/abc-defg-hij"]) != nil)
    #expect(CalendarRules.meetingLink(in: ["https://example.com/agenda", "Room 4"]) == nil)
    // A look-alike host isn't a meeting.
    #expect(CalendarRules.meetingLink(in: ["https://zoom.us.evil.example/j/1"]) == nil)
    #expect(CalendarRules.meetingLink(in: ["http://zoom.us/j/1"]) == nil)
}

@Test func calendarCountdownWords() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    func text(_ minutes: Double, length: Double = 30) -> String? {
        let start = now.addingTimeInterval(minutes * 60)
        return CalendarRules.countdown(from: now, start: start, end: start.addingTimeInterval(length * 60))
    }
    #expect(text(12) == "in 12 min")
    #expect(text(60) == "in 1 h")
    #expect(text(125) == "in 2 h 5 min")
    #expect(text(-5) == "now")
    #expect(text(-60) == nil)
    #expect(text(24 * 60) == nil)
}

// MARK: Now Playing

@Test func nowPlayingReadsMusicAndSpotify() {
    let d = "\u{1F}"
    let music = NowPlayingRules.parse("playing\(d)Song, Part 2\(d)Artist\(d)Album\(d)212,5\(d)30,25\(d)\n", player: .music)
    #expect(music?.title == "Song, Part 2")
    #expect(music?.isPlaying == true)
    #expect(music?.duration == 212.5)
    #expect(music?.position == 30.25)
    #expect(music?.artworkURL == nil)
    let spotify = NowPlayingRules.parse("paused\(d)Tune\(d)Band\(d)LP\(d)180000\(d)12.5\(d)https://i.scdn.co/image/abc", player: .spotify)
    #expect(spotify?.isPlaying == false)
    #expect(spotify?.duration == 180)
    #expect(spotify?.artworkURL?.host() == "i.scdn.co")
}

@Test func nowPlayingIgnoresWhatIsNotATrack() {
    #expect(NowPlayingRules.parse("stopped", player: .music) == nil)
    #expect(NowPlayingRules.parse("", player: .spotify) == nil)
    #expect(NowPlayingRules.parse("execution error: Not authorized to send Apple events to Music. (-1743)", player: .music) == nil)
}

@Test func nowPlayingSpotsRefusedPermission() {
    #expect(NowPlayingRules.isPermissionDenied("execution error: Not authorized to send Apple events to Music. (-1743)"))
    #expect(!NowPlayingRules.isPermissionDenied("playing"))
}

@Test func nowPlayingScriptsNameThePlayerById() {
    #expect(NowPlayingRules.readScript(.spotify).contains("com.spotify.client"))
    #expect(NowPlayingRules.readScript(.music).contains("com.apple.Music"))
    #expect(NowPlayingRules.commandScript(.music, .next).contains("next track"))
    #expect(NowPlayingRules.commandScript(.music, .seek(12.34)).contains("set player position to 12.3"))
    #expect(NowPlayingRules.commandScript(.music, .seek(-3)).contains("to 0.0"))
}

@Test func nowPlayingClock() {
    #expect(NowPlayingRules.clock(212) == "3:32")
    #expect(NowPlayingRules.clock(5) == "0:05")
    #expect(NowPlayingRules.clock(3725) == "1:02:05")
    #expect(NowPlayingRules.clock(-4) == "0:00")
}

@Test func networkCountsOnlyRealInterfaces() {
    for name in ["en0", "en12", "pdp_ip0"] { #expect(NetworkRules.countsTraffic(interface: name)) }
    for name in ["lo0", "utun3", "awdl0", "llw0", "bridge0", "anpi1", "gif0", "stf0", "ap1", "en", "enx"] { #expect(!NetworkRules.countsTraffic(interface: name)) }
}

@Test func networkRateFromCounters() {
    #expect(NetworkRules.rate(from: 1_000, to: 3_000, seconds: 2) == 1_000)
    #expect(NetworkRules.rate(from: 5_000, to: 10, seconds: 1) == nil)
    #expect(NetworkRules.rate(from: 1, to: 2, seconds: 0) == nil)
    #expect(NetworkRules.rate(from: 4_294_967_296, to: 4_294_967_396, seconds: 1) == 100)
}

@Test func networkSpeedWords() {
    #expect(NetworkRules.speed(0, unit: .bytes) == "0 KB/s")
    #expect(NetworkRules.speed(-5, unit: .bytes) == "0 KB/s")
    #expect(NetworkRules.speed(340_000, unit: .bytes) == "340 KB/s")
    #expect(NetworkRules.speed(999_700, unit: .bytes) == "1.0 MB/s")
    #expect(NetworkRules.speed(12_400_000, unit: .bytes) == "12.4 MB/s")
    #expect(NetworkRules.speed(250_000_000, unit: .bytes) == "250 MB/s")
    #expect(NetworkRules.speed(1_500_000_000, unit: .bytes) == "1.5 GB/s")
    #expect(NetworkRules.speed(39_000_000, unit: .bits) == "312 Mbps")
    #expect(NetworkRules.speed(1_000, unit: .bits) == "8 Kbps")
}

@Test func networkMenuBarKeepsItsWidth() {
    func width(_ down: Double, _ up: Double) -> [Int] {
        NetworkRules.menuBarText(down: down, up: up, unit: .bytes).split(separator: "\n").map(\.count)
    }
    #expect(width(0, 12_400_000) == [11, 11])
    #expect(width(999_000, 340_000) == [11, 11])
    let text = NetworkRules.menuBarText(down: 2_000_000, up: 0, unit: .bytes)
    #expect(text.hasPrefix("↑"))
    #expect(text.contains("\n↓"))
}

@Test func networkReadsTheSpeedTest() {
    // The shape networkQuality -c printed on macOS 27.
    let output = #"{"base_rtt":372.2394,"dl_flows":16,"dl_throughput":28742558,"interface_name":"en0","responsiveness":44.65755,"ul_throughput":54356060}"#
    let result = NetworkRules.parseSpeedTest("warning: something\n" + output + "\n")
    #expect(result?.downloadBitsPerSecond == 28_742_558)
    #expect(result?.uploadBitsPerSecond == 54_356_060)
    #expect(result?.latencyMilliseconds == 372.2394)
    #expect(abs((result?.loadedLatencyMilliseconds ?? 0) - 1343.5) < 1)
    #expect(NetworkRules.parseSpeedTest("Error: no connection") == nil)
    #expect(NetworkRules.parseSpeedTest(#"{"error_code":1}"#) == nil)
    #expect(NetworkRules.parseSpeedTest(#"{"dl_throughput":0,"ul_throughput":0}"#) == nil)
}

@Test func worldClockZoneNames() {
    let winter = Date(timeIntervalSince1970: 1_768_000_000) // January 2026
    let summer = Date(timeIntervalSince1970: 1_783_000_000) // July 2026
    func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }
    #expect(WorldClockRules.abbreviation(zone("America/New_York"), at: winter) == "EST")
    #expect(WorldClockRules.abbreviation(zone("America/New_York"), at: summer) == "EDT")
    #expect(WorldClockRules.abbreviation(zone("America/Los_Angeles"), at: winter) == "PST")
    #expect(WorldClockRules.abbreviation(zone("America/Chicago"), at: winter) == "CST")
    #expect(WorldClockRules.abbreviation(zone("Africa/Addis_Ababa"), at: winter) == "EAT")
    #expect(WorldClockRules.abbreviation(zone("Europe/London"), at: winter) == "GMT")
    #expect(WorldClockRules.abbreviation(zone("Europe/London"), at: summer) == "BST")
    #expect(WorldClockRules.abbreviation(zone("Europe/Berlin"), at: summer) == "CEST")
    #expect(WorldClockRules.abbreviation(zone("Asia/Calcutta"), at: winter) == "IST")
    #expect(WorldClockRules.abbreviation(zone("Asia/Urumqi"), at: winter) == nil) // no well-known name: none made up
    #expect(WorldClockRules.zoneTag(zone("America/New_York"), at: winter) == "EST · UTC-5")
    #expect(WorldClockRules.zoneTag(zone("Africa/Nairobi"), at: winter) == "EAT · UTC+3")
    #expect(WorldClockRules.zoneTag(zone("Asia/Urumqi"), at: winter) == "UTC+6")
}

@Test func worldClockSearchFindsNotes() {
    let dallas = WorldCity(name: "Dallas", zone: "America/Chicago")
    #expect(WorldClockRules.matches("", city: dallas, note: nil))
    #expect(WorldClockRules.matches("dalas", city: dallas, note: nil))
    #expect(WorldClockRules.matches("sara", city: dallas, note: "Sára · work"))
    #expect(WorldClockRules.matches("sara work", city: dallas, note: "Sára · work"))
    #expect(!WorldClockRules.matches("mike", city: dallas, note: "Sára · work"))
    #expect(!WorldClockRules.matches("mike", city: dallas, note: nil))
}

@Test func networkLatencyWords() {
    #expect(NetworkRules.latency(14.2) == "14 ms")
    #expect(NetworkRules.latency(1343.5) == "1.3 s")
}

@Test func noteTitles() {
    #expect(NoteRules.title("Groceries\neggs") == "Groceries")
    #expect(NoteRules.title("\n  \n  Second line  \nmore") == "Second line")
    #expect(NoteRules.title("") == "New Note")
    #expect(NoteRules.title(" \n\t") == "New Note")
}

@Test func noteBlankAndWordCount() {
    #expect(NoteRules.isBlank(""))
    #expect(NoteRules.isBlank(" \n\t"))
    #expect(!NoteRules.isBlank(" a "))
    #expect(NoteRules.wordCount("") == "0 words")
    #expect(NoteRules.wordCount("one") == "1 word")
    #expect(NoteRules.wordCount("one two\nthree") == "3 words")
}

@Test func notesListPinnedFirstThenNewest() {
    let (a, b, c) = (UUID(), UUID(), UUID())
    let now = Date.now
    let notes = [NoteSummary(id: a, text: "old", updatedAt: now.addingTimeInterval(-100)),
                 NoteSummary(id: b, text: "new", updatedAt: now),
                 NoteSummary(id: c, text: "pinned", isPinned: true, updatedAt: now.addingTimeInterval(-500))]
    #expect(NoteRules.order(notes) == [c, b, a])
}

@Test func notesListHoldsStillWhileTyping() {
    let (a, b, c) = (UUID(), UUID(), UUID())
    // b was typed in and is now newest, but the list keeps its place; c is new and goes first.
    #expect(NoteRules.arrange([b, a, c], frozen: [a, b]) == [c, a, b])
    #expect(NoteRules.arrange([], frozen: [a]) == [])
}

@Test func noteSearch() {
    let text = "Groceries\neggs, Café au lait\nolive oil"
    #expect(NoteRules.matches("", text: text))
    #expect(NoteRules.matches("EGGS", text: text))
    #expect(NoteRules.matches("cafe oil", text: text))
    #expect(NoteRules.matches("grocries", text: text)) // a typo in the title
    #expect(!NoteRules.matches("butter", text: text))
    #expect(!NoteRules.matches("eggs butter", text: text))
}

@Test func noteListTriggers() {
    #expect(NoteRules.listTrigger("* ") == .bulleted)
    #expect(NoteRules.listTrigger("- ") == .dashed)
    #expect(NoteRules.listTrigger("1. ") == .numbered)
    #expect(NoteRules.listTrigger("2. ") == nil)
    #expect(NoteRules.listTrigger("-") == nil)
    #expect(NoteRules.listTrigger("x ") == nil)
}

@Test func noteListNumbersAndPlainText() {
    #expect(NoteRules.numbers([.numbered, .numbered, nil, .numbered, .bulleted]) == [1, 2, nil, 1, 1])
    let plain = NoteRules.plainText([("Groceries", nil), ("eggs", .bulleted), ("milk", .bulleted),
                                     ("first", .numbered), ("second", .numbered), ("aside", .dashed)])
    #expect(plain == "Groceries\n• eggs\n• milk\n1. first\n2. second\n– aside")
}

// MARK: Compatibility

@Test func compatibilityFollowsTheHardware() {
    let laptop = MacFacts(hasMotionSensor: true, hasCamera: true, hasBattery: true, hasFans: true)
    let air = MacFacts(hasMotionSensor: true, hasCamera: true, hasBattery: true, hasFans: false)
    let mini = MacFacts(hasMotionSensor: false, hasCamera: false, hasBattery: false, hasFans: true)
    let tools = ["launcher", "clipboard", "snippets", "quickNote", "screenshots", "recording", "colors", "camera", "windows", "timer", "pomodoro", "calendar", "worldClock", "nowPlaying", "sound", "mixer", "toggles", "knock", "system", "info", "networkSpeed", "keepAwake"]
    #expect(tools.allSatisfy { CompatibilityRules.support(forTool: $0, on: laptop) == .ready })
    #expect(CompatibilityRules.support(forTool: "knock", on: mini).isUnavailable)
    #expect(CompatibilityRules.support(forTool: "camera", on: mini).note?.contains("Connect") == true)
    #expect(!CompatibilityRules.support(forTool: "camera", on: mini).isUnavailable)
    #expect(CompatibilityRules.support(forTool: "system", on: air) == .limited("This Mac has no fan to show."))
    #expect(CompatibilityRules.support(forTool: "system", on: mini) == .limited("This Mac has no battery to show."))
    #expect(CompatibilityRules.support(forTool: "info", on: mini).note != nil)
    let others = tools.filter { !["knock", "camera", "system", "info"].contains($0) }
    #expect(others.allSatisfy { CompatibilityRules.support(forTool: $0, on: mini) == .ready })
    #expect(tools.allSatisfy { !CompatibilityRules.requirement(forTool: $0).isEmpty })
    #expect(CompatibilityRules.requirement(forTool: "knock").contains("MacBook"))
}

@Test func breaksLongEveryFew() {
    #expect(!BreakRules.isLong(breakNumber: 1, longEvery: 3))
    #expect(BreakRules.isLong(breakNumber: 3, longEvery: 3))
    #expect(BreakRules.isLong(breakNumber: 6, longEvery: 3))
    #expect(!BreakRules.isLong(breakNumber: 3, longEvery: 0))
}

@Test func breaksFollowYourHours() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        // 2026-11-09 is a Monday, 2026-11-14 a Saturday.
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }
    var plan = BreakPlan()
    #expect(BreakRules.isWithinHours(plan, at: at(9, 3), calendar: calendar))
    plan.limitHours = true
    #expect(BreakRules.isWithinHours(plan, at: at(9, 9), calendar: calendar))
    #expect(!BreakRules.isWithinHours(plan, at: at(9, 18), calendar: calendar))
    #expect(!BreakRules.isWithinHours(plan, at: at(9, 8, 59), calendar: calendar))
    plan.weekdaysOnly = true
    #expect(!BreakRules.isWithinHours(plan, at: at(14, 10), calendar: calendar))
    plan.weekdaysOnly = false
    plan.startMinute = 22 * 60
    plan.endMinute = 2 * 60
    #expect(BreakRules.isWithinHours(plan, at: at(9, 23), calendar: calendar))
    #expect(BreakRules.isWithinHours(plan, at: at(9, 1), calendar: calendar))
    #expect(!BreakRules.isWithinHours(plan, at: at(9, 12), calendar: calendar))
    plan.endMinute = plan.startMinute
    #expect(BreakRules.isWithinHours(plan, at: at(9, 12), calendar: calendar))
}

@Test func breaksPauseOnlyForChosenReasons() {
    #expect(BreakRules.pause(happening: [.video, .meeting], enabled: Set(BreakPause.allCases)) == .meeting)
    #expect(BreakRules.pause(happening: [.video], enabled: [.meeting]) == nil)
    #expect(BreakRules.pause(happening: [], enabled: Set(BreakPause.allCases)) == nil)
}

@Test func breaksCountOnlyScreenTime() {
    #expect(BreakRules.step(idle: 2, paused: false, withinHours: true) == .count)
    #expect(BreakRules.step(idle: 2, paused: true, withinHours: true) == .hold)
    #expect(BreakRules.step(idle: 2, paused: false, withinHours: false) == .hold)
    #expect(BreakRules.step(idle: 90, paused: false, withinHours: true) == .hold)
    #expect(BreakRules.step(idle: 200, paused: true, withinHours: true) == .reset)
}

@Test func breaksSkipByStrictness() {
    #expect(BreakRules.canSkip(.relaxed, elapsed: 0))
    #expect(!BreakRules.canSkip(.balanced, elapsed: 2))
    #expect(BreakRules.canSkip(.balanced, elapsed: 5))
    #expect(!BreakRules.canSkip(.strict, elapsed: 600))
    #expect(BreakRules.snoozesLeft(used: 1, allowed: 3) == 2)
    #expect(BreakRules.snoozesLeft(used: 5, allowed: 3) == 0)
}

@Test func breaksWriteLengths() {
    #expect(BreakRules.lengthTitle(20) == "20 sec")
    #expect(BreakRules.lengthTitle(90) == "1 min 30 sec")
    #expect(BreakRules.lengthTitle(300) == "5 min")
    #expect(BreakRules.timeTitle(minute: 13 * 60 + 5, locale: Locale(identifier: "en_GB")) == "13:05")
}

// MARK: Ethiopian calendar

private let addis = TimeZone(identifier: "Africa/Addis_Ababa")!
private let eth = EthiopianRules.ethiopian(timeZone: addis, firstWeekday: 2)
private let greg = EthiopianRules.gregorian(timeZone: addis)
private func g(_ y: Int, _ m: Int, _ d: Int) -> Date { greg.date(from: DateComponents(year: y, month: m, day: d))! }

@Test("Fasika matches known years", arguments: [
    (2023, 4, 16), (2024, 5, 5), (2025, 4, 20), (2026, 4, 12), (2027, 5, 2), (2030, 4, 28),
])
func fasikaDates(year: Int, month: Int, day: Int) {
    let easter = EthiopianRules.fasika(gregorianYear: year)
    #expect(easter.month == month && easter.day == day)
}

@Test func ethiopianNamesAndLeapYears() {
    #expect(EthiopianRules.format(g(2026, 12, 23), in: eth) == "Tahsas 14, 2019")
    #expect(EthiopianRules.formatAmharic(g(2026, 12, 23), in: eth) == "ታኅሣሥ 14 2019")
    // Pagume has 6 days before a year that starts on September 12.
    #expect(EthiopianRules.format(g(2023, 9, 11), in: eth) == "Pagume 6, 2015")
    #expect(EthiopianRules.format(g(2023, 9, 12), in: eth) == "Meskerem 1, 2016")
}

@Test func holidaysOfAYear() {
    let days = EthiopianRules.holidays(inEthiopianYear: 2016, ethiopian: eth, gregorian: greg)
    func date(_ name: String) -> Date? { days.first { $0.name == name }?.date }
    #expect(date("Enkutatash") == g(2023, 9, 12))
    #expect(date("Meskel") == g(2023, 9, 28))
    #expect(date("Genna") == g(2024, 1, 7))       // Tahsas 28 that year
    #expect(date("Timket") == g(2024, 1, 20))     // Ter 11 after a Pagume 6
    #expect(date("Adwa Victory Day") == g(2024, 3, 2))
    #expect(date("Siklet") == g(2024, 5, 3))
    #expect(date("Fasika") == g(2024, 5, 5))
    #expect(date("Labour Day") == g(2024, 5, 1))
    #expect(date("Patriots' Victory Day") == g(2024, 5, 5))
    #expect(date("Derg Downfall Day") == g(2024, 5, 28))
    #expect(date("Eid al-Fitr") == g(2024, 4, 10))
    #expect(date("Eid al-Adha") == g(2024, 6, 16))
    #expect(days.filter(\.isExpected).map(\.name).sorted() == ["Eid al-Adha", "Eid al-Fitr", "Mawlid"])
    #expect(days == days.sorted { $0.date < $1.date })
}

@Test func upcomingHolidaysCrossTheNewYear() {
    let next = EthiopianRules.upcoming(from: g(2026, 9, 1), count: 3, ethiopian: eth, gregorian: greg)
    #expect(next.map(\.name) == ["Enkutatash", "Meskel", "Genna"])
    #expect(next.allSatisfy { $0.date >= g(2026, 9, 1) })
    #expect(EthiopianRules.holidays(on: g(2027, 1, 7), ethiopian: eth, gregorian: greg).map(\.name) == ["Genna"])
    #expect(EthiopianRules.daysAway(from: g(2026, 12, 23), to: g(2027, 1, 7), gregorian: greg) == "In 15 days")
    #expect(EthiopianRules.daysAway(from: g(2026, 12, 23), to: g(2026, 12, 24), gregorian: greg) == "Tomorrow")
}

@Test("Typed dates in either calendar", arguments: [
    ("Meskerem 17 2019", 2026, 9, 27, true),
    ("17 meskel", -1, -1, -1, false),
    ("ጥር 11 2019", 2027, 1, 19, true),
    ("Tir 11", 2027, 1, 19, true),
    ("Jan 7 2027", 2027, 1, 7, false),
    ("7 January 2027", 2027, 1, 7, false),
    ("2027-01-07", 2027, 1, 7, false),
    ("Pagume 6 2019", 2027, 9, 11, true),
])
func typedDates(text: String, year: Int, month: Int, day: Int, ethiopian: Bool) {
    let found = EthiopianRules.parse(text, now: g(2026, 12, 23), ethiopian: eth, gregorian: greg)
    if year < 0 { #expect(found == nil); return }
    #expect(found?.date == g(year, month, day))
    #expect(found?.typed == (ethiopian ? .ethiopian : .gregorian))
}

@Test func typedDatesThatDontExist() {
    let now = g(2026, 12, 23)
    for text in ["Pagume 6 2018", "Pagume 7", "Feb 30 2027", "Meskerem 31", "hello", "", "12", "ma 3"] {
        #expect(EthiopianRules.parse(text, now: now, ethiopian: eth, gregorian: greg) == nil, "\(text)")
    }
}
