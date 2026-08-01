import Cocoa
import ServiceManagement

// ============================================================
//  Axol — a tiny desk axolotl that keeps you human.
//  Reminds you to stand, drink water, eat, and do chores.
// ============================================================

// MARK: - Palette

enum Palette {
    /// Base hue (0-1) and saturation scale for the whole pet. Set from config
    /// at launch and by the Color menu at runtime. Every element hue is an
    /// offset from baseHue, so any base color yields a coherent scheme.
    static var baseHue: Double = 0.55
    static var satScale: CGFloat = 1.0
    static var shimmerOn = true

    /// Advanced once per frame from PetView.draw. Drives the slow hue shimmer
    /// that makes the colors read as iridescent.
    static var phase: Double = 0

    static func wrap(_ h: Double) -> CGFloat {
        var v = h.truncatingRemainder(dividingBy: 1)
        if v < 0 { v += 1 }
        return CGFloat(v)
    }

    static func iri(_ hueOff: Double, _ sat: CGFloat, _ bri: CGFloat,
                    offset: Double = 0, alpha: CGFloat = 1) -> NSColor {
        let shimmer = shimmerOn ? 0.05 * sin(phase + offset) : 0.0
        return NSColor(calibratedHue: wrap(baseHue + hueOff + shimmer),
                       saturation: min(1, sat * satScale), brightness: bri, alpha: alpha)
    }

    static var body: NSColor    { iri(0.00, 0.36, 0.97) }
    static var belly: NSColor   { iri(-0.03, 0.16, 1.00, offset: 0.9) }
    static var tail: NSColor    { iri(0.03, 0.30, 0.98, offset: 1.7) }
    static var outline: NSColor { iri(0.05, 0.52, 0.58, offset: 0.5) }
    static var gill: NSColor    { iri(0.08, 0.55, 0.96, offset: 2.4) }
    static var cheek: NSColor   { iri(0.17, 0.30, 0.99, offset: 3.1, alpha: 0.8) }
    static let dark     = NSColor(srgbRed: 0.11, green: 0.14, blue: 0.24, alpha: 1)
    static let bubbleBG = NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 0.96)
}

// MARK: - Config

struct AppConfig: Codable {
    var standEveryMinutes: Int = 50
    var waterEveryMinutes: Int = 60
    var lunchTime: String = "12:00"
    var dinnerTime: String = "18:00"
    var choresTime: String = "17:00"
    var soundEnabled: Bool = true
    var petHue: Double = 0.55
    var petSaturation: Double = 0.55
    var shimmer: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        standEveryMinutes = (try? c.decode(Int.self, forKey: .standEveryMinutes)) ?? 50
        waterEveryMinutes = (try? c.decode(Int.self, forKey: .waterEveryMinutes)) ?? 60
        lunchTime  = (try? c.decode(String.self, forKey: .lunchTime))  ?? "12:00"
        dinnerTime = (try? c.decode(String.self, forKey: .dinnerTime)) ?? "18:00"
        choresTime = (try? c.decode(String.self, forKey: .choresTime)) ?? "17:00"
        soundEnabled = (try? c.decode(Bool.self, forKey: .soundEnabled)) ?? true
        petHue = (try? c.decode(Double.self, forKey: .petHue)) ?? 0.55
        petSaturation = (try? c.decode(Double.self, forKey: .petSaturation)) ?? 0.55
        shimmer = (try? c.decode(Bool.self, forKey: .shimmer)) ?? true
    }
}

enum ConfigStore {
    static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Axol", isDirectory: true)
    }
    static var url: URL { dir.appendingPathComponent("config.json") }

    static func load() -> AppConfig {
        if let d = try? Data(contentsOf: url),
           let c = try? JSONDecoder().decode(AppConfig.self, from: d) {
            return c
        }
        let c = AppConfig()
        save(c)
        return c
    }

    static func save(_ c: AppConfig) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(c) { try? d.write(to: url) }
    }
}

// MARK: - User

enum UserInfo {
    static let firstName: String = {
        let full = NSFullUserName()
        if let f = full.split(separator: " ").first, !f.isEmpty { return String(f) }
        return ""
    }()
    static var greeting: String { firstName.isEmpty ? "Hi!" : "Hi \(firstName)!" }
}

// MARK: - Lines

enum Lines {
    static let stand = [
        "Stretch break! Stand up and move for a minute.",
        "You've been sitting a while. Up you get!",
        "Time to stand, stretch, and shake it out."
    ]
    static let water = [
        "Hydration check: drink some water.",
        "Blub blub. Water time!",
        "Grab a glass of water. I'll wait."
    ]
    static let lunch = [
        "It's lunchtime. Go eat something real!",
        "Lunch break! Screens off, food on."
    ]
    static let dinner = [
        "Dinner time. Step away and go eat.",
        "Time for dinner. The work will keep."
    ]
    static let chores = [
        "Chore o'clock! Knock those chores out.",
        "Quick chore sweep! Future you says thanks."
    ]
    static let praise = ["Nice!", "Good job!", "Blub! Proud of you.", "That's the stuff."]
    static let clicks = [
        UserInfo.greeting, "Blub blub.", "You're doing great.", "Boop received.",
        "Back to it!", "I believe in you.", "Wanna trade? You swim, I type."
    ]
    static let wake = ["Blub! I'm up.", "Whuh? I was resting my eyes."]
}

// MARK: - Reminder engine

final class ReminderEngine {
    var config: AppConfig
    private(set) var nextStand: Date
    private(set) var nextWater: Date
    var snoozedUntil: Date?
    private var firedToday: [String: String] = [:]
    var onRemind: ((String) -> Void)?

    init(config: AppConfig) {
        self.config = config
        let now = Date()
        nextStand = now.addingTimeInterval(Double(config.standEveryMinutes) * 60)
        nextWater = now.addingTimeInterval(Double(config.waterEveryMinutes) * 30) // staggered first run
    }

    func apply(config: AppConfig) {
        self.config = config
        resetIntervals()
    }

    func resetIntervals() {
        let now = Date()
        nextStand = now.addingTimeInterval(Double(config.standEveryMinutes) * 60)
        nextWater = now.addingTimeInterval(Double(config.waterEveryMinutes) * 60)
    }

    var isSnoozed: Bool {
        if let s = snoozedUntil { return Date() < s }
        return false
    }

    func snooze(minutes: Int) {
        let until = Date().addingTimeInterval(Double(minutes) * 60)
        snoozedUntil = until
        if nextStand < until { nextStand = until.addingTimeInterval(60) }
        if nextWater < until { nextWater = until.addingTimeInterval(180) }
    }

    func resume() { snoozedUntil = nil }

    func tick() {
        let now = Date()
        if let s = snoozedUntil {
            if now < s { return }
            snoozedUntil = nil
        }
        if now >= nextStand {
            nextStand = now.addingTimeInterval(Double(config.standEveryMinutes) * 60)
            onRemind?(Lines.stand.randomElement()!)
        }
        if now >= nextWater {
            nextWater = now.addingTimeInterval(Double(config.waterEveryMinutes) * 60)
            onRemind?(Lines.water.randomElement()!)
        }
        checkDaily("lunch",  config.lunchTime,  Lines.lunch,  now: now)
        checkDaily("dinner", config.dinnerTime, Lines.dinner, now: now)
        checkDaily("chores", config.choresTime, Lines.chores, now: now)
    }

    private func checkDaily(_ key: String, _ time: String, _ lines: [String], now: Date) {
        guard let sched = ReminderEngine.todayAt(time) else { return }
        let day = ReminderEngine.dayString(now)
        guard firedToday[key] != day else { return }
        if now >= sched && now < sched.addingTimeInterval(90 * 60) {
            firedToday[key] = day
            onRemind?(lines.randomElement()!)
        }
    }

    static func todayAt(_ hhmm: String) -> Date? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
    }

    static func dayString(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    func upcoming() -> [(String, Date)] {
        var items: [(String, Date)] = [("Stand", nextStand), ("Water", nextWater)]
        let now = Date()
        let dailies = [("Lunch", config.lunchTime), ("Dinner", config.dinnerTime), ("Chores", config.choresTime)]
        for (name, t) in dailies {
            if var d = ReminderEngine.todayAt(t) {
                if d < now { d = d.addingTimeInterval(86400) }
                items.append((name, d))
            }
        }
        return items.sorted { $0.1 < $1.1 }
    }
}

// MARK: - Pet view

final class PetView: NSView {
    private let cx: CGFloat = 125
    private let bodyCY: CGFloat = 78
    private let headCY: CGFloat = 112

    private var startTime = Date()
    private var t: TimeInterval { Date().timeIntervalSince(startTime) }

    private enum Anim { case none, jump, spin, wiggle, squish, nom }
    private var anim: Anim = .none
    private var animStart: TimeInterval = 0

    private var sleeping = false
    private var lastInteraction = Date()
    private var nextIdleRoll: TimeInterval = 8

    private var nextBlink: TimeInterval = 2
    private var blinkUntil: TimeInterval = 0
    private var lookX: CGFloat = 0
    private var lookUntil: TimeInterval = 0
    private var flutterUntil: TimeInterval = 0

    private var bubbleText: String?
    private var bubbleSticky = false
    private var bubbleDismissAt: TimeInterval = 0
    private var pending: [String] = []
    private var nextNudge: TimeInterval = .infinity

    var soundEnabled = true
    var onMenu: ((NSEvent) -> Void)?
    var onMoved: (() -> Void)?

    private var dragStartMouse = NSPoint.zero
    private var dragStartOrigin = NSPoint.zero
    private var dragging = false

    private var timer: Timer?
    private var lastSound: NSSound?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let tm = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.frameTick()
        }
        RunLoop.main.add(tm, forMode: .common)
        timer = tm
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: State machine

    private func animDuration(_ a: Anim) -> TimeInterval {
        switch a {
        case .jump:   return 0.65
        case .spin:   return 0.8
        case .wiggle: return 0.9
        case .squish: return 0.5
        case .nom:    return 1.4
        case .none:   return 0
        }
    }

    private func startAnim(_ a: Anim) {
        sleeping = false
        anim = a
        animStart = t
    }

    func nom() {
        startAnim(.nom)
        bubbleText = nil
        bubbleSticky = false
        showBubble("Nom nom! Thanks. Now you: snack and water.", sticky: false, duration: 4.5)
    }

    private func frameTick() {
        let now = t
        if anim != .none, now - animStart > animDuration(anim) { anim = .none }
        if now >= nextBlink {
            blinkUntil = now + 0.13
            nextBlink = now + Double.random(in: 2.2...6.0)
        }
        if bubbleText != nil, now >= bubbleDismissAt {
            bubbleText = nil
            bubbleSticky = false
            nextNudge = .infinity
            showNextPendingIfAny()
        }
        if bubbleSticky, now >= nextNudge {
            startAnim(.wiggle)
            nextNudge = now + 20
        }
        if now >= nextIdleRoll {
            nextIdleRoll = now + Double.random(in: 7...16)
            if anim == .none && !sleeping && bubbleText == nil {
                rollIdleEvent(now)
            }
        }
        guard window?.isVisible == true else { return }
        needsDisplay = true
    }

    private func rollIdleEvent(_ now: TimeInterval) {
        let idleFor = Date().timeIntervalSince(lastInteraction)
        let roll = Int.random(in: 0..<100)
        if idleFor > 300 && roll < 25 {
            sleeping = true
            return
        }
        switch roll % 5 {
        case 0:
            lookX = CGFloat([-5, 5].randomElement()!)
            lookUntil = now + Double.random(in: 1.5...3.0)
        case 1:
            flutterUntil = now + 1.6
        case 2:
            startAnim(.jump)
        case 3:
            startAnim(.wiggle)
        default:
            break
        }
    }

    // MARK: Bubbles

    private func showBubble(_ msg: String, sticky: Bool, duration: TimeInterval) {
        bubbleText = msg
        bubbleSticky = sticky
        bubbleDismissAt = t + duration
        if sticky { nextNudge = t + 15 }
    }

    func sayTransient(_ msg: String, seconds: TimeInterval = 3.5) {
        if bubbleSticky { return }
        showBubble(msg, sticky: false, duration: seconds)
    }

    func remind(_ msg: String) {
        lastInteraction = Date()
        if bubbleText != nil && bubbleSticky {
            pending.append(msg)
            return
        }
        showBubble(msg, sticky: true, duration: 600)
        startAnim(.jump)
        playPop()
    }

    private func showNextPendingIfAny() {
        guard bubbleText == nil, !pending.isEmpty else { return }
        let msg = pending.removeFirst()
        showBubble(msg, sticky: true, duration: 600)
        startAnim(.jump)
        playPop()
    }

    private func playPop() {
        guard soundEnabled, window?.isVisible == true else { return }
        if let s = NSSound(named: "Pop") {
            s.volume = 0.35
            s.play()
            lastSound = s
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        let dx = cur.x - dragStartMouse.x
        let dy = cur.y - dragStartMouse.y
        if !dragging && (abs(dx) + abs(dy)) > 4 { dragging = true }
        if dragging {
            window?.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            dragging = false
            onMoved?()
            return
        }
        handleClick()
    }

    override func rightMouseDown(with event: NSEvent) {
        onMenu?(event)
    }

    private func handleClick() {
        lastInteraction = Date()
        if sleeping {
            sleeping = false
            showBubble(Lines.wake.randomElement()!, sticky: false, duration: 2.5)
            startAnim(.wiggle)
            return
        }
        if bubbleSticky {
            bubbleText = nil
            bubbleSticky = false
            nextNudge = .infinity
            startAnim(.squish)
            showBubble(Lines.praise.randomElement()!, sticky: false, duration: 2.0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) { [weak self] in
                self?.showNextPendingIfAny()
            }
            return
        }
        let anims: [Anim] = [.jump, .spin, .wiggle, .squish]
        startAnim(anims.randomElement()!)
        if Int.random(in: 0..<10) < 4 {
            showBubble(Lines.clicks.randomElement()!, sticky: false, duration: 2.5)
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let now = t
        Palette.phase = now * 0.8
        var jumpY: CGFloat = 0
        var rot: CGFloat = 0
        var sx: CGFloat = 1
        var sy: CGFloat = 1
        let p: Double = anim == .none ? 0 : min(1, (now - animStart) / animDuration(anim))
        switch anim {
        case .jump:
            jumpY = 48 * CGFloat(sin(Double.pi * p))
            sy = 1 + 0.06 * CGFloat(sin(Double.pi * p))
            sx = 1 - 0.04 * CGFloat(sin(Double.pi * p))
        case .spin:
            let e = p * p * (3 - 2 * p)
            rot = CGFloat(360 * e)
        case .wiggle:
            rot = CGFloat(sin(p * Double.pi * 5) * 9 * (1 - p))
        case .squish:
            sx = 1 + 0.16 * CGFloat(sin(Double.pi * p))
            sy = 1 - 0.13 * CGFloat(sin(Double.pi * p))
        case .nom, .none:
            break
        }
        let breathRate: Double = sleeping ? 1.1 : 2.0
        let breathAmp: CGFloat = sleeping ? 0.03 : 0.015
        let breath: CGFloat = 1 + breathAmp * CGFloat(sin(now * breathRate))

        // Shadow (not transformed)
        let shW: CGFloat = 96 * (1 - jumpY / 160)
        let shadow = NSBezierPath(ovalIn: NSRect(x: cx - shW / 2, y: 26, width: shW, height: 12))
        NSColor.black.withAlphaComponent(0.13).setFill()
        shadow.fill()

        NSGraphicsContext.saveGraphicsState()
        let tr = NSAffineTransform()
        tr.translateX(by: cx, yBy: bodyCY + jumpY)
        tr.rotate(byDegrees: rot)
        tr.scaleX(by: sx, yBy: sy)
        tr.translateX(by: -cx, yBy: -bodyCY)
        tr.concat()
        drawPet(now: now, breath: breath)
        NSGraphicsContext.restoreGraphicsState()

        drawOverlay(now: now, jumpY: jumpY)
    }

    private func fillStroke(_ path: NSBezierPath, _ fill: NSColor) {
        fill.setFill()
        path.fill()
        Palette.outline.setStroke()
        path.lineWidth = 2
        path.stroke()
    }

    /// A slowly sweeping gradient band (cooler hue to warmer hue around the
    /// base color), clipped to the given path. Layered over the flat fill it
    /// produces the iridescent sheen. Holds still when shimmer is off.
    private func sheen(_ path: NSBezierPath, now: TimeInterval) {
        let angle: CGFloat = Palette.shimmerOn ? CGFloat(90 + 35 * sin(now * 0.55)) : 115
        let c1 = NSColor(calibratedHue: Palette.wrap(Palette.baseHue - 0.07),
                         saturation: min(1, 0.50 * Palette.satScale), brightness: 1.0, alpha: 0.30)
        let mid = NSColor(calibratedHue: Palette.wrap(Palette.baseHue),
                          saturation: 0.00, brightness: 1.0, alpha: 0.0)
        let c2 = NSColor(calibratedHue: Palette.wrap(Palette.baseHue + 0.17),
                         saturation: min(1, 0.38 * Palette.satScale), brightness: 1.0, alpha: 0.26)
        if let g = NSGradient(colors: [c1, mid, c2]) {
            g.draw(in: path, angle: angle)
        }
    }

    private func drawPet(now: TimeInterval, breath: CGFloat) {
        let sway = CGFloat(sin(now * 1.6)) * 6

        // Tail (behind body)
        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: cx + 6, y: bodyCY - 24))
        tail.curve(to: NSPoint(x: cx + 66 + sway, y: bodyCY + 14 + sway * 0.4),
                   controlPoint1: NSPoint(x: cx + 40, y: bodyCY - 30),
                   controlPoint2: NSPoint(x: cx + 66 + sway, y: bodyCY - 14))
        tail.curve(to: NSPoint(x: cx + 10, y: bodyCY + 2),
                   controlPoint1: NSPoint(x: cx + 52 + sway * 0.6, y: bodyCY + 16),
                   controlPoint2: NSPoint(x: cx + 30, y: bodyCY + 10))
        tail.close()
        fillStroke(tail, Palette.tail)

        // Feet
        let legL = NSBezierPath(ovalIn: NSRect(x: cx - 30, y: bodyCY - 40, width: 17, height: 11))
        let legR = NSBezierPath(ovalIn: NSRect(x: cx + 13, y: bodyCY - 40, width: 17, height: 11))
        fillStroke(legL, Palette.body)
        fillStroke(legR, Palette.body)

        // Body
        let bodyRY: CGFloat = 34 * breath
        let body = NSBezierPath(ovalIn: NSRect(x: cx - 40, y: bodyCY - bodyRY, width: 80, height: bodyRY * 2))
        fillStroke(body, Palette.body)
        let belly = NSBezierPath(ovalIn: NSRect(x: cx - 22, y: bodyCY - 26, width: 44, height: 26))
        Palette.belly.setFill()
        belly.fill()
        sheen(body, now: now)

        // Gills behind head
        drawGills(now: now)

        // Head
        let head = NSBezierPath(ovalIn: NSRect(x: cx - 44, y: headCY - 36, width: 88, height: 72))
        fillStroke(head, Palette.body)
        sheen(head, now: now)

        drawFace(now: now)
    }

    private func drawGills(now: TimeInterval) {
        let flutter: Double = now < flutterUntil ? 3.0 : 1.0
        let baseAngles: [Double] = [58.0, 28.0, -2.0]
        for side in [-1.0, 1.0] {
            for (i, baseAngle) in baseAngles.enumerated() {
                let a: Double = side > 0 ? baseAngle : 180.0 - baseAngle
                let wig = sin(now * 3.1 + Double(i) * 0.9 + (side > 0 ? 0.0 : 1.3)) * 5.0 * flutter
                let ang: Double = a + wig * (side > 0 ? 1.0 : -1.0)
                let rad = ang * Double.pi / 180.0
                let px = cx + CGFloat(cos(rad)) * 40
                let py = headCY + CGFloat(sin(rad)) * 33
                NSGraphicsContext.saveGraphicsState()
                let tr = NSAffineTransform()
                tr.translateX(by: px, yBy: py)
                tr.rotate(byDegrees: CGFloat(ang))
                tr.concat()
                let lengths: [CGFloat] = [26, 28, 24]
                let len = lengths[i]
                let stalk = NSBezierPath(roundedRect: NSRect(x: -2, y: -3.5, width: len, height: 7),
                                         xRadius: 3.5, yRadius: 3.5)
                Palette.gill.setFill()
                stalk.fill()
                let offsets: [CGFloat] = [len * 0.35, len * 0.65, len * 0.95]
                for (j, lx) in offsets.enumerated() {
                    let r: CGFloat = 5.5 - CGFloat(j) * 1.0
                    let ly: CGFloat = j % 2 == 0 ? 4.0 : -4.0
                    let lobe = NSBezierPath(ovalIn: NSRect(x: lx - r, y: ly - r, width: r * 2, height: r * 2))
                    Palette.gill.setFill()
                    lobe.fill()
                }
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }

    private func drawFace(now: TimeInterval) {
        let blink = now < blinkUntil || sleeping
        let look: CGFloat = now < lookUntil ? lookX : 0
        let eyeY = headCY + 8
        for ex in [cx - 17, cx + 17] {
            if blink {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ex - 5 + look, y: eyeY))
                p.curve(to: NSPoint(x: ex + 5 + look, y: eyeY),
                        controlPoint1: NSPoint(x: ex - 2 + look, y: eyeY - 3),
                        controlPoint2: NSPoint(x: ex + 2 + look, y: eyeY - 3))
                p.lineWidth = 2
                p.lineCapStyle = .round
                Palette.dark.setStroke()
                p.stroke()
            } else {
                let e = NSBezierPath(ovalIn: NSRect(x: ex - 4.5 + look, y: eyeY - 4.5, width: 9, height: 9))
                Palette.dark.setFill()
                e.fill()
                let hl = NSBezierPath(ovalIn: NSRect(x: ex - 1 + look, y: eyeY + 0.5, width: 3, height: 3))
                NSColor.white.withAlphaComponent(0.9).setFill()
                hl.fill()
            }
        }
        for chx in [cx - 28, cx + 28] {
            let c = NSBezierPath(ovalIn: NSRect(x: chx - 5.5, y: headCY - 4, width: 11, height: 7))
            Palette.cheek.setFill()
            c.fill()
        }
        let talking = bubbleText != nil
        let chewing = anim == .nom
        if chewing || talking {
            let open: Double = chewing ? abs(sin(now * 9)) : 0.7
            let mh: CGFloat = 4 + 5 * CGFloat(open)
            let m = NSBezierPath(ovalIn: NSRect(x: cx - 5, y: headCY - 13, width: 10, height: mh))
            Palette.dark.setFill()
            m.fill()
        } else {
            let m = NSBezierPath()
            m.appendArc(withCenter: NSPoint(x: cx, y: headCY - 4), radius: 9,
                        startAngle: 205, endAngle: 335, clockwise: false)
            m.lineWidth = 2
            m.lineCapStyle = .round
            Palette.dark.setStroke()
            m.stroke()
        }
    }

    private func drawOverlay(now: TimeInterval, jumpY: CGFloat) {
        if sleeping {
            let font = NSFont.systemFont(ofSize: 13, weight: .bold)
            for i in 0..<3 {
                let phase = (now * 0.5 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1)
                let alpha = (1 - phase) * 0.8
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: Palette.outline.withAlphaComponent(CGFloat(alpha))
                ]
                let pt = NSPoint(x: cx + 40 + CGFloat(i) * 9 + CGFloat(sin(now + Double(i))) * 2,
                                 y: headCY + 34 + CGFloat(phase) * 34)
                ("z" as NSString).draw(at: pt, withAttributes: attrs)
            }
        }
        guard let text = bubbleText else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: Palette.dark
        ]
        let maxTextW: CGFloat = bounds.width - 44
        let tRect = (text as NSString).boundingRect(with: NSSize(width: maxTextW, height: 200),
                                                    options: [.usesLineFragmentOrigin],
                                                    attributes: attrs)
        let bw = ceil(tRect.width) + 22
        let bh = ceil(tRect.height) + 16
        let bx = cx - bw / 2
        let byCap = bounds.height - 6 - bh
        let by = min(byCap, headCY + 44 + jumpY)
        let rect = NSRect(x: bx, y: by, width: bw, height: bh)
        let bubble = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        Palette.bubbleBG.setFill()
        bubble.fill()
        Palette.outline.setStroke()
        bubble.lineWidth = 1.5
        bubble.stroke()
        let tailFill = NSBezierPath()
        tailFill.move(to: NSPoint(x: cx - 7, y: by + 2))
        tailFill.line(to: NSPoint(x: cx, y: by - 9))
        tailFill.line(to: NSPoint(x: cx + 7, y: by + 2))
        tailFill.close()
        Palette.bubbleBG.setFill()
        tailFill.fill()
        let tailStroke = NSBezierPath()
        tailStroke.move(to: NSPoint(x: cx - 7, y: by + 1))
        tailStroke.line(to: NSPoint(x: cx, y: by - 9))
        tailStroke.line(to: NSPoint(x: cx + 7, y: by + 1))
        tailStroke.lineWidth = 1.5
        Palette.outline.setStroke()
        tailStroke.stroke()
        (text as NSString).draw(in: NSRect(x: bx + 11, y: by + 8, width: ceil(tRect.width) + 2, height: ceil(tRect.height)),
                                withAttributes: attrs)
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: NSPanel!
    var petView: PetView!
    var engine: ReminderEngine!
    var config = AppConfig()
    private var hideTimer: Timer?
    private var engineTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        enforceSingleInstance()

        config = ConfigStore.load()
        Palette.baseHue = config.petHue
        Palette.satScale = CGFloat(config.petSaturation / 0.55)
        Palette.shimmerOn = config.shimmer
        NSApp.applicationIconImage = makeDockIcon()

        engine = ReminderEngine(config: config)

        let w: CGFloat = 250
        let h: CGFloat = 260
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false

        petView = PetView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        petView.soundEnabled = config.soundEnabled
        panel.contentView = petView

        positionPanel()
        panel.orderFrontRegardless()

        petView.onMenu = { [weak self] event in self?.showMenu(with: event) }
        petView.onMoved = { [weak self] in self?.saveOrigin() }
        engine.onRemind = { [weak self] msg in self?.petView.remind(msg) }

        let et = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.engine.tick() }
        RunLoop.main.add(et, forMode: .common)
        engineTimer = et

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.petView.sayTransient("\(UserInfo.greeting) I'll nudge you to stand, hydrate, eat, and do chores. Right-click me for options.", seconds: 9)
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return true
    }

    private func enforceSingleInstance() {
        let id = Bundle.main.bundleIdentifier ?? "dev.axol.pet"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !others.isEmpty {
            NSApp.terminate(nil)
        }
    }

    // MARK: Positioning

    private func positionPanel() {
        let d = UserDefaults.standard
        if let s = d.string(forKey: "AxolOrigin") {
            let parts = s.split(separator: ",").compactMap { Double($0) }
            if parts.count == 2 {
                panel.setFrameOrigin(NSPoint(x: parts[0], y: parts[1]))
                clampToScreen()
                return
            }
        }
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: vf.maxX - panel.frame.width - 12, y: vf.minY + 4))
        }
    }

    private func saveOrigin() {
        let o = panel.frame.origin
        UserDefaults.standard.set("\(o.x),\(o.y)", forKey: "AxolOrigin")
    }

    @objc private func screensChanged() { clampToScreen() }

    private func clampToScreen() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let vf = screen.visibleFrame
        var o = panel.frame.origin
        o.x = min(max(o.x, vf.minX - 60), vf.maxX - panel.frame.width + 60)
        o.y = min(max(o.y, vf.minY - 10), vf.maxY - panel.frame.height)
        panel.setFrameOrigin(o)
    }

    @objc private func didWake() { engine.resetIntervals() }

    // MARK: Menu

    private func showMenu(with event: NSEvent) {
        let menu = NSMenu()
        let fmt = DateFormatter()
        fmt.timeStyle = .short

        if engine.isSnoozed, let until = engine.snoozedUntil {
            menu.addItem(NSMenuItem(title: "Snoozed until \(fmt.string(from: until))", action: nil, keyEquivalent: ""))
        } else {
            for (name, date) in engine.upcoming().prefix(3) {
                menu.addItem(NSMenuItem(title: "\(name): \(fmt.string(from: date))", action: nil, keyEquivalent: ""))
            }
        }
        menu.addItem(.separator())
        menu.addItem(makeItem("Feed Axol a Snack", #selector(feedSnack)))
        menu.addItem(.separator())
        if engine.isSnoozed {
            menu.addItem(makeItem("Resume Reminders", #selector(resumeReminders)))
        } else {
            menu.addItem(makeItem("Snooze Reminders 30 Minutes", #selector(snooze30)))
            menu.addItem(makeItem("Snooze Reminders 2 Hours", #selector(snooze120)))
        }
        menu.addItem(makeItem("Hide for 1 Hour", #selector(hideForHour)))
        menu.addItem(makeItem("Minimize to Dock", #selector(minimizeToDock)))
        menu.addItem(.separator())
        let login = makeItem("Start at Login", #selector(toggleLoginItem))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let colorMenu = NSMenu()
        for (name, hue, sat) in AppDelegate.colorPresets {
            let it = NSMenuItem(title: name, action: #selector(pickPreset(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = ["hue": hue, "sat": sat]
            if abs(config.petHue - hue) < 0.01 { it.state = .on }
            colorMenu.addItem(it)
        }
        colorMenu.addItem(.separator())
        colorMenu.addItem(makeItem("Custom…", #selector(openColorPicker)))
        let shimmerItem = makeItem("Shimmer", #selector(toggleShimmer))
        shimmerItem.state = config.shimmer ? .on : .off
        colorMenu.addItem(shimmerItem)
        let colorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
        menu.setSubmenu(colorMenu, for: colorItem)
        menu.addItem(colorItem)

        menu.addItem(makeItem("Edit Settings…", #selector(editSettings)))
        menu.addItem(makeItem("Reload Settings", #selector(reloadSettings)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit Axol", #selector(quit)))
        NSMenu.popUpContextMenu(menu, with: event, for: petView)
    }

    private func makeItem(_ title: String, _ sel: Selector) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        it.target = self
        return it
    }

    @objc private func feedSnack() { petView.nom() }

    @objc private func snooze30() {
        engine.snooze(minutes: 30)
        petView.sayTransient("Okay. Quiet for 30 minutes.", seconds: 3)
    }

    @objc private func snooze120() {
        engine.snooze(minutes: 120)
        petView.sayTransient("Okay. Quiet for 2 hours.", seconds: 3)
    }

    @objc private func resumeReminders() {
        engine.resume()
        petView.sayTransient("Reminders back on!", seconds: 3)
    }

    @objc private func hideForHour() {
        panel.orderOut(nil)
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: false) { [weak self] _ in
            self?.showPanel()
        }
    }

    @objc private func minimizeToDock() {
        panel.orderOut(nil)
    }

    private func showPanel() {
        hideTimer?.invalidate()
        hideTimer = nil
        clampToScreen()
        panel.orderFrontRegardless()
    }

    @objc private func toggleLoginItem() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled {
                try svc.unregister()
                petView.sayTransient("Okay, I won't start at login.", seconds: 3)
            } else {
                try svc.register()
                petView.sayTransient("I'll be here when you log in.", seconds: 3)
            }
        } catch {
            petView.sayTransient("Couldn't change the login setting: \(error.localizedDescription)", seconds: 5)
        }
    }

    // MARK: Color picking

    static let colorPresets: [(String, Double, Double)] = [
        ("Iridescent Blue", 0.55, 0.55),
        ("Axolotl Pink", 0.95, 0.50),
        ("Seafoam", 0.42, 0.50),
        ("Lavender", 0.75, 0.45),
        ("Sunset Gold", 0.10, 0.60)
    ]

    private func applyColor(hue: Double, sat: Double) {
        config.petHue = hue
        config.petSaturation = sat
        ConfigStore.save(config)
        Palette.baseHue = hue
        Palette.satScale = CGFloat(sat / 0.55)
        NSApp.applicationIconImage = makeDockIcon()
        petView.needsDisplay = true
    }

    @objc private func pickPreset(_ sender: NSMenuItem) {
        guard let d = sender.representedObject as? [String: Double],
              let hue = d["hue"], let sat = d["sat"] else { return }
        applyColor(hue: hue, sat: sat)
    }

    @objc private func openColorPicker() {
        let cp = NSColorPanel.shared
        cp.showsAlpha = false
        cp.isContinuous = true
        cp.color = NSColor(calibratedHue: Palette.wrap(config.petHue),
                           saturation: CGFloat(config.petSaturation), brightness: 0.95, alpha: 1)
        cp.setTarget(self)
        cp.setAction(#selector(customColorChanged(_:)))
        NSApp.activate(ignoringOtherApps: true)
        cp.makeKeyAndOrderFront(nil)
    }

    @objc private func customColorChanged(_ sender: Any?) {
        guard let panel = sender as? NSColorPanel,
              let c = panel.color.usingColorSpace(.deviceRGB) else { return }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        applyColor(hue: Double(h), sat: Double(max(0.15, min(1.0, s))))
    }

    @objc private func toggleShimmer() {
        config.shimmer.toggle()
        ConfigStore.save(config)
        Palette.shimmerOn = config.shimmer
        petView.needsDisplay = true
    }

    @objc private func editSettings() {
        if !FileManager.default.fileExists(atPath: ConfigStore.url.path) {
            ConfigStore.save(config)
        }
        NSWorkspace.shared.open(ConfigStore.url)
    }

    @objc private func reloadSettings() {
        config = ConfigStore.load()
        engine.apply(config: config)
        petView.soundEnabled = config.soundEnabled
        petView.sayTransient("Settings reloaded.", seconds: 3)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Dock icon

    private func makeDockIcon() -> NSImage {
        let size = NSSize(width: 256, height: 256)
        return NSImage(size: size, flipped: false) { rect in
            let bg = NSBezierPath(roundedRect: rect.insetBy(dx: 16, dy: 16), xRadius: 52, yRadius: 52)
            NSColor(calibratedHue: Palette.wrap(Palette.baseHue), saturation: 0.10,
                    brightness: 1.0, alpha: 1).setFill()
            bg.fill()
            for side in [-1.0, 1.0] {
                for a in [30.0, 0.0, -30.0] {
                    let ang = (side > 0 ? a : 180.0 - a) * Double.pi / 180.0
                    let px = 128 + cos(ang) * 78
                    let py = 128 + sin(ang) * 64
                    let g = NSBezierPath(ovalIn: NSRect(x: px - 17, y: py - 17, width: 34, height: 34))
                    Palette.gill.setFill()
                    g.fill()
                }
            }
            let head = NSBezierPath(ovalIn: NSRect(x: 40, y: 52, width: 176, height: 152))
            Palette.body.setFill()
            head.fill()
            head.lineWidth = 6
            Palette.outline.setStroke()
            head.stroke()
            if let g = NSGradient(colors: [
                NSColor(calibratedHue: Palette.wrap(Palette.baseHue - 0.07), saturation: 0.45, brightness: 1.0, alpha: 0.35),
                NSColor(calibratedHue: Palette.wrap(Palette.baseHue), saturation: 0.00, brightness: 1.0, alpha: 0.0),
                NSColor(calibratedHue: Palette.wrap(Palette.baseHue + 0.17), saturation: 0.35, brightness: 1.0, alpha: 0.30)
            ]) {
                g.draw(in: head, angle: 115)
            }
            for ex in [92.0, 164.0] {
                let e = NSBezierPath(ovalIn: NSRect(x: ex - 10, y: 128, width: 20, height: 20))
                Palette.dark.setFill()
                e.fill()
            }
            for chx in [76.0, 180.0] {
                let c = NSBezierPath(ovalIn: NSRect(x: chx - 13, y: 100, width: 26, height: 16))
                Palette.cheek.setFill()
                c.fill()
            }
            let m = NSBezierPath()
            m.appendArc(withCenter: NSPoint(x: 128, y: 112), radius: 20,
                        startAngle: 210, endAngle: 330, clockwise: false)
            m.lineWidth = 6
            m.lineCapStyle = .round
            Palette.dark.setStroke()
            m.stroke()
            return true
        }
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)

let mainMenu = NSMenu()
let appItem = NSMenuItem()
mainMenu.addItem(appItem)
let appMenu = NSMenu()
appMenu.addItem(NSMenuItem(title: "Hide Axol", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
appMenu.addItem(NSMenuItem(title: "Quit Axol", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
appItem.submenu = appMenu
app.mainMenu = mainMenu

app.run()
