import AppKit
import QuartzCore

/// 反馈弹窗左边的夜空，每个光点代表一条反馈。星星分远中近三层往左漂（近快远慢），偶尔划过流星；
/// 提交时飞来一颗属于用户的星星，落定后跟着一起漂。
/// 动画全部交给 Core Animation 在渲染服务里合成，主线程不逐帧重画；弹窗关闭时图层随视图释放。
final class FeedbackSkyView: NSView {
    private struct Depth {
        let speed: CGFloat
        let count: Int
        let radius: ClosedRange<CGFloat>
        let haloChance: Double
    }

    private static let depths = [
        Depth(speed: 2.5, count: 50, radius: 0.35...0.7, haloChance: 0),
        Depth(speed: 4.5, count: 36, radius: 0.5...1.0, haloChance: 0.04),
        Depth(speed: 7, count: 14, radius: 0.9...1.8, haloChance: 0.45)
    ]
    private static let tints = [rgb(0xFFFFFF), rgb(0xFFFFFF), rgb(0xDCE5FF), rgb(0xFFF0D2)]
    static let bottomColor = rgb(0x211C42)
    private static let youColor = rgb(0xFFD27A)
    // 星星漂得很慢，30 帧已经足够顺滑，省下渲染服务的一半功夫
    private static let frameRate = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    private static let flight: CFTimeInterval = 1.15

    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private let youTitle: String
    private var strips: [CALayer] = []
    private var meteorTimer: Timer?
    private var you: (strip: CALayer, x: CGFloat, y: CGFloat, labels: [CALayer])?
    private var labelHide: DispatchWorkItem?

    init(frame: NSRect, youTitle: String) {
        self.youTitle = youTitle
        super.init(frame: frame)
        // 图层托管视图：子图层由这里全权管理，不和子视图混排
        layer = CALayer()
        wantsLayer = true
        layer?.masksToBounds = true
        build()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        meteorTimer?.invalidate()
        meteorTimer = nil
        if window != nil, !reduceMotion { scheduleMeteor() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        func apply(_ layer: CALayer) {
            layer.contentsScale = scale
            layer.sublayers?.forEach(apply)
        }
        layer.map(apply)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self))
    }

    // 悬停在自己那颗星上时显示「这一颗是你」
    override func mouseMoved(with event: NSEvent) {
        guard let position = youPosition() else { return }
        let point = convert(event.locationInWindow, from: nil)
        let near = hypot(point.x - position.x, point.y - position.y) < 14
        if near {
            setLabel(visible: true)
        } else if labelHide == nil {
            setLabel(visible: false)
        }
    }

    override func mouseExited(with event: NSEvent) {
        if labelHide == nil { setLabel(visible: false) }
    }

    // MARK: - 夜空

    private func build() {
        guard let root = layer else { return }
        let width = bounds.width, height = bounds.height

        let background = CAGradientLayer()
        background.frame = bounds
        background.colors = [Self.bottomColor, Self.rgb(0x131A40), Self.rgb(0x0A0F26)]
        background.locations = [0, 0.45, 1]
        background.startPoint = CGPoint(x: 0.5, y: 0)
        background.endPoint = CGPoint(x: 0.5, y: 1)
        root.addSublayer(background)
        root.addSublayer(Self.glow(center: CGPoint(x: width * 0.15, y: -height * 0.02), radius: height * 0.8,
                                   color: Self.rgb(0x7F68FF), alpha: 0.22))
        root.addSublayer(Self.glow(center: CGPoint(x: width * 0.95, y: height * 0.95), radius: height * 0.55,
                                   color: Self.rgb(0x4C8DFF), alpha: 0.10))

        for depth in Self.depths {
            // 两份同样的星星并排，整条往左平移一个宽度后无缝循环
            let strip = CALayer()
            strip.anchorPoint = .zero
            strip.frame = CGRect(x: 0, y: 0, width: width * 2, height: height)
            for _ in 0..<depth.count {
                let radius = CGFloat.random(in: depth.radius)
                let alpha = Float.random(in: 0.3...0.95)
                let tint = Self.tints.randomElement()!
                let halo = Double.random(in: 0..<1) < depth.haloChance
                let x = CGFloat.random(in: 0..<width)
                // 越往上越密，只铺上面 62%，下半截留给文字
                let y = height - pow(CGFloat.random(in: 0..<1), 1.5) * height * 0.62
                let twinkle = (duration: Double.random(in: 1.6...4.5), offset: Double.random(in: 0..<4.5))
                for copy in 0..<2 {
                    let star = makeStar(radius: radius, color: tint, alpha: alpha, halo: halo, twinkle: twinkle)
                    star.position = CGPoint(x: x + CGFloat(copy) * width, y: y)
                    strip.addSublayer(star)
                }
            }
            if !reduceMotion {
                let drift = CABasicAnimation(keyPath: "position.x")
                drift.fromValue = 0
                drift.toValue = -width
                drift.duration = width / depth.speed
                drift.repeatCount = .infinity
                drift.timeOffset = Double.random(in: 0..<drift.duration)
                drift.preferredFrameRateRange = Self.frameRate
                strip.add(drift, forKey: "drift")
            }
            root.addSublayer(strip)
            strips.append(strip)
        }

        // 往下渐暗，文字落在这里
        let fade = CAGradientLayer()
        fade.frame = bounds
        fade.colors = [Self.bottomColor.copy(alpha: 0.94)!, Self.bottomColor.copy(alpha: 0.94)!, Self.bottomColor.copy(alpha: 0)!]
        fade.locations = [0, 0.42, 0.64]
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: 1)
        fade.zPosition = 1
        root.addSublayer(fade)
    }

    private func makeStar(radius: CGFloat, color: CGColor, alpha: Float, halo: Bool,
                          twinkle: (duration: Double, offset: Double)?) -> CALayer {
        let star = CALayer()
        star.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        star.cornerRadius = radius
        star.backgroundColor = color
        star.opacity = alpha
        if halo {
            let glow = Self.glow(center: CGPoint(x: radius, y: radius), radius: radius * 5.5, color: color, alpha: 0.38)
            star.addSublayer(glow)
        }
        if let twinkle, !reduceMotion {
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = alpha
            animation.toValue = alpha * 0.36
            animation.duration = twinkle.duration
            animation.timeOffset = twinkle.offset
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.preferredFrameRateRange = Self.frameRate
            star.add(animation, forKey: "twinkle")
        }
        return star
    }

    private static func glow(center: CGPoint, radius: CGFloat, color: CGColor, alpha: CGFloat) -> CAGradientLayer {
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.colors = [color.copy(alpha: alpha)!, color.copy(alpha: 0)!]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        glow.position = center
        return glow
    }

    private static func rgb(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    // MARK: - 流星

    private func scheduleMeteor() {
        meteorTimer = Timer.scheduledTimer(withTimeInterval: .random(in: 7...13), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.shootMeteor()
                self?.scheduleMeteor()
            }
        }
    }

    private func shootMeteor() {
        guard let root = layer else { return }
        let width = bounds.width, height = bounds.height
        let start = CGPoint(x: width * .random(in: 0.35...1.1), y: height - height * .random(in: 0...0.18))
        let travel = CGVector(dx: -207, dy: -112)
        let meteor = CAGradientLayer()
        meteor.colors = [CGColor(gray: 1, alpha: 0), CGColor(gray: 1, alpha: 0.9)]
        meteor.startPoint = CGPoint(x: 0, y: 0.5)
        meteor.endPoint = CGPoint(x: 1, y: 0.5)
        meteor.bounds = CGRect(x: 0, y: 0, width: 48, height: 1.1)
        meteor.cornerRadius = 0.55
        meteor.anchorPoint = CGPoint(x: 1, y: 0.5)
        meteor.position = start
        meteor.opacity = 0
        meteor.setAffineTransform(CGAffineTransform(rotationAngle: atan2(travel.dy, travel.dx)))
        root.insertSublayer(meteor, below: strips.last)

        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = start
        move.toValue = CGPoint(x: start.x + travel.dx, y: start.y + travel.dy)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0.9, 0]
        let group = CAAnimationGroup()
        group.animations = [move, fade]
        group.duration = 0.9
        CATransaction.begin()
        CATransaction.setCompletionBlock { meteor.removeFromSuperlayer() }
        meteor.add(group, forKey: "shoot")
        CATransaction.commit()
    }

    // MARK: - 属于你的那颗星

    /// 从右下角（提交按钮那边）沿弧线飞进来，落定时泛起一圈光
    func sendStar() {
        guard you == nil, let root = layer else { return }
        let width = bounds.width, height = bounds.height
        let target = CGPoint(x: width * .random(in: 0.38...0.68), y: height - height * .random(in: 0.12...0.3))
        guard !reduceMotion else {
            land(at: target, in: root)
            return
        }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: width + 12, y: height * 0.1))
        path.addQuadCurve(to: target, control: CGPoint(x: width * 0.9, y: height * 0.8))
        let easeOut = CAMediaTimingFunction(controlPoints: 0.33, 1, 0.68, 1)
        var flying: [CALayer] = []
        // 拖尾是一串越来越小、越来越淡的光点，沿同一条路径依次晚一点出发
        for index in 0..<11 {
            let dot = index == 0
                ? makeStar(radius: 1.7, color: Self.youColor, alpha: 1, halo: true, twinkle: nil)
                : makeStar(radius: 1.7 - CGFloat(index) * 0.1, color: Self.youColor,
                           alpha: Float(1 - Double(index) / 11) * 0.8, halo: false, twinkle: nil)
            dot.position = path.currentPoint
            dot.zPosition = 2
            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = path
            move.calculationMode = .paced
            move.timingFunction = easeOut
            move.duration = Self.flight
            move.beginTime = CACurrentMediaTime() + Double(index) * 0.02
            move.fillMode = .both
            move.isRemovedOnCompletion = false
            dot.add(move, forKey: "fly")
            root.addSublayer(dot)
            flying.append(dot)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flight) { [weak self] in
            flying.forEach { $0.removeFromSuperlayer() }
            self?.land(at: target, in: root)
        }
    }

    private func land(at target: CGPoint, in root: CALayer) {
        let strip = strips[1]
        // 落进中间那层，跟着它一起漂；按那层此刻的位移换算到条带里的坐标
        let offset = strip.presentation()?.position.x ?? strip.position.x
        let width = bounds.width
        let x = (target.x - offset).truncatingRemainder(dividingBy: width)
        var labels: [CALayer] = []
        for copy in 0..<2 {
            let star = makeStar(radius: 2.4, color: Self.youColor, alpha: 1, halo: true, twinkle: nil)
            star.position = CGPoint(x: x + CGFloat(copy) * width, y: target.y)
            if !reduceMotion {
                let breathe = CABasicAnimation(keyPath: "opacity")
                breathe.fromValue = 1
                breathe.toValue = 0.72
                breathe.duration = 1.9
                breathe.autoreverses = true
                breathe.repeatCount = .infinity
                breathe.preferredFrameRateRange = Self.frameRate
                star.add(breathe, forKey: "breathe")
            }
            strip.addSublayer(star)
            let label = makeLabel()
            label.position = CGPoint(x: star.position.x + 10 + label.bounds.width / 2, y: target.y + 14)
            strip.addSublayer(label)
            labels.append(label)
        }
        you = (strip, x, target.y, labels)

        if !reduceMotion {
            let ring = CAShapeLayer()
            ring.path = CGPath(ellipseIn: CGRect(x: -25, y: -25, width: 50, height: 50), transform: nil)
            ring.fillColor = nil
            ring.strokeColor = Self.youColor
            ring.lineWidth = 1.2
            ring.position = target
            ring.opacity = 0
            ring.zPosition = 2
            root.addSublayer(ring)
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.12
            grow.toValue = 1
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.75
            fade.toValue = 0
            let pulse = CAAnimationGroup()
            pulse.animations = [grow, fade]
            pulse.duration = 0.9
            pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
            ring.add(pulse, forKey: "pulse")
            CATransaction.commit()
        }

        setLabel(visible: true)
        let hide = DispatchWorkItem { [weak self] in
            self?.labelHide = nil
            self?.setLabel(visible: false)
        }
        labelHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: hide)
    }

    private func makeLabel() -> CALayer {
        let font = NSFont.fanito(ofSize: 10.5, weight: .medium)
        let size = (youTitle as NSString).size(withAttributes: [.font: font])
        let pill = CALayer()
        pill.bounds = CGRect(x: 0, y: 0, width: ceil(size.width) + 14, height: 18)
        pill.cornerRadius = 9
        pill.backgroundColor = CGColor(gray: 1, alpha: 0.16)
        pill.opacity = 0
        let text = CATextLayer()
        text.string = NSAttributedString(string: youTitle, attributes: [.font: font, .foregroundColor: NSColor.white])
        text.alignmentMode = .center
        text.frame = CGRect(x: 0, y: (18 - ceil(size.height)) / 2, width: pill.bounds.width, height: ceil(size.height))
        text.contentsScale = window?.backingScaleFactor ?? 2
        pill.addSublayer(text)
        return pill
    }

    private func setLabel(visible: Bool) {
        you?.labels.forEach { $0.opacity = visible ? 1 : 0 }
    }

    private func youPosition() -> CGPoint? {
        guard let you else { return nil }
        let offset = you.strip.presentation()?.position.x ?? you.strip.position.x
        var x = you.x + offset
        if x < 0 { x += bounds.width }
        return CGPoint(x: x, y: you.y)
    }
}
