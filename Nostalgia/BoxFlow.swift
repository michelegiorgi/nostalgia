import AppKit
import SceneKit
import SwiftUI

/// The library as a row of 3D boxes, the selected game facing forward in the middle.
struct BoxFlow: View {
    var games: [Game]
    @Binding var selection: Set<Game.ID>
    /// The width the row has with the inspector hidden. The scene keeps it while the inspector slides, so it never resizes then.
    var finalWidth: CGFloat
    var canLaunch: Bool
    var onLaunch: (Set<Game.ID>) -> Void
    var onReveal: (Set<Game.ID>) -> Void
    /// The boxes in view are all on screen. The switch to Box Flow, or the window opening in it, waits for this.
    var onDrawn: () -> Void

    private var selected: Game? {
        games.first { selection.contains($0.id) }
    }

    var body: some View {
        Color.clear
            .overlay(alignment: .leading) {
                BoxFlowScene(
                    games: games,
                    selectedID: selected?.id,
                    canLaunch: canLaunch,
                    onSelect: { selection = [$0] },
                    onLaunch: { onLaunch([$0]) },
                    onReveal: { onReveal([$0]) },
                    onDrawn: onDrawn
                )
                .overlay {
                    GeometryReader { area in
                        caption
                            .frame(maxWidth: .infinity)
                            .offset(y: BoxFlowLayout.captionTop(in: area.size.height))
                    }
                    .allowsHitTesting(false)
                }
                .frame(width: finalWidth > 0 ? finalWidth : nil)
            }
            .clipped()
            .accessibilityElement()
            .accessibilityLabel("Box Flow")
            .accessibilityValue(selected?.title ?? "")
            .accessibilityAdjustableAction { direction in
                guard let index = games.firstIndex(where: { selection.contains($0.id) }) else { return }
                let next = direction == .increment ? index + 1 : index - 1
                if games.indices.contains(next) { selection = [games[next].id] }
            }
    }

    /// Under the box in the middle, over its reflection.
    private var caption: some View {
        VStack(spacing: 2) {
            Text(selected?.title ?? " ")
                .font(.title3.weight(.semibold))
                .lineLimit(1)
            Text(selected?.yearText ?? "")
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 32)
    }
}

private struct BoxFlowScene: NSViewRepresentable {
    var games: [Game]
    var selectedID: Game.ID?
    var canLaunch: Bool
    var onSelect: (Game.ID) -> Void
    var onLaunch: (Game.ID) -> Void
    var onReveal: (Game.ID) -> Void
    var onDrawn: () -> Void

    func makeNSView(context: Context) -> BoxFlowView { BoxFlowView() }

    func updateNSView(_ view: BoxFlowView, context: Context) {
        view.canLaunch = canLaunch
        view.onSelect = onSelect
        view.onLaunch = onLaunch
        view.onReveal = onReveal
        view.onDrawn = onDrawn
        view.show(games, selectedID: selectedID)
    }

    static func dismantleNSView(_ view: BoxFlowView, coordinator: ()) { view.stop() }
}

/// Where a box stands for its distance from the middle, counted in games.
enum BoxFlowLayout {
    static let sideYaw: CGFloat = 1.08
    /// From the side of the box in the middle to the first box beside it, and from there to each next one.
    static let firstGap: CGFloat = 9.5
    static let spacing: CGFloat = 6.8
    /// The width of a box not built yet.
    static let usualWidth: CGFloat = 14
    static let sideDepth: CGFloat = -9
    /// How far the box in the middle turns by hand: enough to show its side, never its back.
    static let mostSpin: CGFloat = .pi / 4

    /// The box follows the hand at first and resists more and more, up to `mostSpin`.
    static func spin(forPull pull: CGFloat) -> CGFloat { mostSpin * tanh(pull / mostSpin) }
    static func pull(forSpin spin: CGFloat) -> CGFloat {
        mostSpin * atanh(min(max(spin / mostSpin, -0.999), 0.999))
    }

    private static let fieldOfView: CGFloat = 26
    private static let eye = SCNVector3(0, 13, 72)
    private static let aim = SCNVector3(0, 7.2, 0)
    /// The boxes grow with the view up to this height, that of a window 880 points tall. In a taller one they keep
    /// their size, and a wider one shows more of them.
    static let fullHeight: CGFloat = 796
    /// Where the foot of the box in the middle is, as a share of the view's height from the top, up to `fullHeight`.
    static let floorLine: CGFloat = {
        let front: CGFloat = 1.2
        let below = atan(eye.y / (eye.z - front)) - atan((eye.y - aim.y) / eye.z)
        return 0.5 + tan(below) / tan(fieldOfView / 2 * .pi / 180) / 2
    }()
    /// Where the caption starts, partway down the reflection. The camera's aim is always in the middle of the view,
    /// so past `fullHeight` the caption keeps its distance from there, as the boxes do.
    static func captionTop(in height: CGFloat) -> CGFloat {
        height / 2 + (floorLine + 0.11 - 0.5) * min(height, fullHeight)
    }

    /// The vertical field of view, in degrees. Past `fullHeight` it opens as the view grows, which keeps the boxes' size.
    static func fieldOfView(height: CGFloat) -> CGFloat {
        let half = tan(fieldOfView / 2 * .pi / 180) * max(height / fullHeight, 1)
        return atan(half) * 2 * 180 / .pi
    }

    /// How many games on each side of the middle are in a view of this size, the last one in part.
    static func visibleReach(in size: CGSize) -> Int {
        guard size.width > 0, size.height > 0 else { return 0 }
        let focal = min(size.height, fullHeight) / 2 / tan(fieldOfView / 2 * .pi / 180)
        let edge = size.width / 2 / focal
        var reach = 0
        while reach < 40 {
            let next = CGFloat(reach)
            let near = usualWidth / 2 + firstGap + next * spacing - usualWidth / 2 * cos(sideYaw)
            if near / (eye.z - sideDepth + next * 0.5) > edge { break }
            reach += 1
        }
        return reach
    }

    static func place(_ node: SCNNode, offset: CGFloat, middleWidth: CGFloat, spin: CGFloat = 0) {
        let distance = abs(offset)
        let side: CGFloat = offset < 0 ? -1 : 1
        let near = min(distance, 1)
        let turn = near * near * (3 - 2 * near)
        node.position = SCNVector3(
            side * (near * (middleWidth / 2 + firstGap) + max(distance - 1, 0) * spacing),
            0,
            turn * sideDepth - max(distance - 1, 0) * 0.5
        )
        node.eulerAngles = SCNVector3(0, -side * turn * sideYaw + spin * (1 - near), 0)
    }

    static func makeScene() -> SCNScene {
        let scene = SCNScene()
        scene.lightingEnvironment.contents = studio
        scene.lightingEnvironment.intensity = 1.2

        let camera = SCNCamera()
        camera.fieldOfView = fieldOfView
        camera.projectionDirection = .vertical
        camera.zNear = 5
        camera.zFar = 200
        let cameraNode = SCNNode()
        cameraNode.name = "camera"
        cameraNode.camera = camera
        cameraNode.position = eye
        cameraNode.look(at: aim)
        scene.rootNode.addChildNode(cameraNode)

        // The studio is dark so its reflection doesn't gray the blacks; most of the light on the covers is this one.
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 620
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 380
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.eulerAngles = SCNVector3(-0.6, 0.25, 0)
        scene.rootNode.addChildNode(keyNode)
        return scene
    }

    /// A photo studio around the boxes: dark walls, a light ceiling, and a tall soft light on each side,
    /// which slides over a box's gloss as it turns.
    static let studio: CGImage? = {
        let width = 512, height = 256
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let gray = CGColorSpace(name: CGColorSpace.sRGB)!
        let walls = CGGradient(colorsSpace: gray, colors: [
            CGColor(srgbRed: 0.14, green: 0.14, blue: 0.15, alpha: 1),
            CGColor(srgbRed: 0.24, green: 0.24, blue: 0.25, alpha: 1),
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
        ] as CFArray, locations: [0, 0.5, 1])!
        context.drawLinearGradient(walls, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        for center in stride(from: 64, to: width, by: 128) {
            let light = CGRect(x: center - 16, y: 100, width: 32, height: 100)
            context.setShadow(offset: .zero, blur: 14, color: CGColor(gray: 1, alpha: 1))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(light)
        }
        return context.makeImage()
    }()
}

/// Draws a box of each kind and the light out of sight, so the graphics card has their shaders before Box Flow first opens.
/// Compiling them then held up the main thread for a third of a second.
enum BoxFlowWarmUp {
    static func run() async {
        await Task.detached(priority: .utility) {
            let scene = BoxFlowLayout.makeScene()
            let aura = BoxFlowAura()
            for (index, system) in [GameSystem.nes, .playstation, .playstation2].enumerated() {
                let box = GameBox.build(GameBoxContent(system: system, title: system.title))
                BoxFlowLayout.place(box.node, offset: CGFloat(index - 1), middleWidth: BoxFlowLayout.usualWidth)
                scene.rootNode.addChildNode(box.node)
                if index == 1 { aura.show(around: box.size, at: box.node, level: 1) }
            }
            scene.rootNode.addChildNode(aura.node)
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = scene
            renderer.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
            _ = renderer.snapshot(atTime: 0, with: CGSize(width: 320, height: 200), antialiasingMode: .multisampling4X)
        }.value
    }
}

/// The light around the box in the middle, on as Box Flow opens and once a box is clicked. It is drawn before the boxes, on a plane through the
/// middle of the box, so it only shows around it.
private final class BoxFlowAura {
    let node: SCNNode
    private let material = SCNMaterial()

    init() {
        let side: CGFloat = 60
        let plane = SCNPlane(width: side, height: side)
        material.lightingModel = .constant
        material.diffuse.contents = NSColor.white
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.readsFromDepthBuffer = false
        // The distance from the box's outline gives the light its strength. It fades below the floor.
        material.shaderModifiers = [.fragment: """
        #pragma arguments
        float halfWidth;
        float halfHeight;
        float strength;
        float3 tint;
        #pragma transparent
        #pragma body
        float2 spot = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xy;
        float2 past = max(abs(spot) - float2(halfWidth, halfHeight), float2(0.0));
        float away = length(past) / 0.65;
        float light = strength * exp(-away * sqrt(away)) * smoothstep(-halfHeight - 1.0, -halfHeight + 3.0, spot.y);
        // Linear here and blended by the window once encoded, as the reflection in `GameBox`.
        _output.color = float4(tint * pow(light, 2.2), light);
        """]
        plane.materials = [material]
        node = SCNNode(geometry: plane)
        node.renderingOrder = -10
        node.isHidden = true
        node.castsShadow = false
        setTint(.controlAccentColor)
    }

    func setTint(_ color: NSColor) {
        guard let space = CGColorSpace(name: CGColorSpace.linearSRGB),
              let parts = color.cgColor.converted(to: space, intent: .defaultIntent, options: nil)?.components,
              parts.count >= 3
        else { return }
        material.setValue(NSValue(scnVector3: SCNVector3(parts[0], parts[1], parts[2])), forKey: "tint")
    }

    func show(around size: BoxSize, at box: SCNNode, level: CGFloat) {
        node.isHidden = level <= 0
        guard level > 0 else { return }
        let yaw = box.eulerAngles.y
        node.position = SCNVector3(box.position.x, size.height / 2, box.position.z)
        // As wide as the box looks from the front while it is turned by hand.
        let width = abs(cos(yaw)) * size.width + abs(sin(yaw)) * size.depth
        material.setValue(Float(width / 2), forKey: "halfWidth")
        material.setValue(Float(size.height / 2), forKey: "halfHeight")
        material.setValue(Float(level * 0.45), forKey: "strength")
    }
}

/// Moves the row. It runs on SceneKit's rendering thread, which holds the scene while it waits for the display:
/// moving the boxes from the main thread made that thread wait too, a whole frame each time.
private final class BoxFlowStage: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    struct Box {
        var node: SCNNode
        var size: BoxSize
        var index: Int
    }

    struct State {
        /// The game in the middle, with fractions while the row moves, and where it is headed.
        var position: CGFloat = 0
        var velocity: CGFloat = 0
        var target: CGFloat = 0
        /// The row follows a hand, so it keeps close to it.
        var isHeld = false
        /// The turn given by hand to the box in the middle, and its speed on the way back.
        var spin: CGFloat = 0
        var spinVelocity: CGFloat = 0
        var isSpinHeld = false
        /// How far a jump runs: the boxes built on each side.
        var reach: CGFloat
        var boxes: [Game.ID: Box] = [:]
        /// The game clicked, or selected as Box Flow opens, and how much of its light shows. It goes out as the row moves on.
        var lit: Game.ID?
        var light: CGFloat = 0
        /// The game the light is around, the last one while it goes out, and its box.
        var lightID: Game.ID?
        var lightBox: Box?
        /// Frames still to draw before the boxes in view count as on screen; nil when nobody waits for them.
        var framesToDrawn: Int?

        var isSettled: Bool {
            position == target && velocity == 0 && !isSpinHeld && spin == 0 && spinVelocity == 0
                && (lit == nil ? light == 0 : light == 1 && lightID == lit)
        }

        mutating func jump(to index: CGFloat) {
            target = index
            position = index
            velocity = 0
        }
    }

    /// Called on the main thread as another game reaches the middle, and when the row comes to rest.
    var onMiddle: @MainActor () -> Void = {}
    var onRest: @MainActor () -> Void = {}
    /// Called once on the main thread, when the boxes in view are on screen.
    var onDrawn: @MainActor () -> Void = {}

    private let lock = NSLock()
    private var state: State
    private var shown: [Game.ID: SCNNode] = [:]
    let aura = BoxFlowAura()
    private var lastTime: TimeInterval = 0
    private var lastMiddle: Int?
    /// Frames drawn since the row came to rest. A few follow the last move, so it is on screen before drawing stops.
    private var restFrames = 0

    init(reach: Int) {
        state = State(reach: CGFloat(reach))
    }

    @discardableResult
    func update<Result>(_ change: (inout State) -> Result) -> Result {
        lock.withLock { change(&state) }
    }

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard let root = renderer.scene?.rootNode else { return }
        let state = lock.withLock {
            advance(by: lastTime == 0 ? 1 / 60 : time - lastTime)
            return self.state
        }
        lastTime = state.isSettled ? 0 : time

        var leaving: [SCNNode] = []
        for (id, node) in shown where state.boxes[id]?.node !== node {
            node.removeFromParentNode()
            leaving.append(node)
            shown[id] = nil
        }
        // Freeing a box takes a moment too, so it doesn't happen on this thread.
        if !leaving.isEmpty {
            let boxes = Leaving(nodes: leaving)
            leaving = []
            DispatchQueue.global(qos: .utility).async { _ = boxes }
        }
        // While the row moves, the room in the middle goes from one box's width to the next one's.
        let lower = state.position.rounded(.down)
        let share = state.position - lower
        var middleWidth: CGFloat = BoxFlowLayout.usualWidth
        for box in state.boxes.values {
            if box.index == Int(lower) { middleWidth += (box.size.width - BoxFlowLayout.usualWidth) * (1 - share) }
            if box.index == Int(lower) + 1 { middleWidth += (box.size.width - BoxFlowLayout.usualWidth) * share }
        }
        for (id, box) in state.boxes {
            let offset = CGFloat(box.index) - state.position
            BoxFlowLayout.place(box.node, offset: offset, middleWidth: middleWidth, spin: state.spin)
            if shown[id] == nil {
                shown[id] = box.node
                root.addChildNode(box.node)
            }
        }

        if let box = state.lightBox {
            if aura.node.parent == nil { root.addChildNode(aura.node) }
            // It grows as its box comes to the middle, and is full halfway there.
            let near = min(max(1 - abs(CGFloat(box.index) - state.position), 0) * 2, 1)
            aura.show(around: box.size, at: box.node, level: state.light * near)
        }

        let middle = Int(state.position.rounded())
        if middle != lastMiddle {
            lastMiddle = middle
            DispatchQueue.main.async { self.onMiddle() }
        }
        restFrames = state.isSettled ? restFrames + 1 : 0
        if restFrames >= 3 {
            restFrames = 0
            DispatchQueue.main.async { self.onRest() }
        }
    }

    func renderer(_ renderer: any SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        let isDrawn = lock.withLock {
            guard let left = state.framesToDrawn else { return false }
            state.framesToDrawn = left > 1 ? left - 1 : nil
            return left <= 1
        }
        if isDrawn { DispatchQueue.main.async { self.onDrawn() } }
    }

    private struct Leaving: @unchecked Sendable {
        let nodes: [SCNNode]
    }

    private func advance(by elapsed: TimeInterval) {
        if let lit = self.state.lit, self.state.boxes[lit]?.index != Int(self.state.target.rounded()) { self.state.lit = nil }
        // The light of the last game goes out before the next one's comes on.
        if let lit = self.state.lit, self.state.light == 0 { self.state.lightID = lit }
        if let id = self.state.lightID, let box = self.state.boxes[id] { self.state.lightBox = box }
        guard !self.state.isSettled else { return }
        var state = self.state
        defer { self.state = state }
        let time = CGFloat(min(max(elapsed, 0.001), 0.05))
        // A jump across the library starts close to its end, instead of running past every box.
        if abs(state.target - state.position) > state.reach {
            state.position = state.target - (state.target > state.position ? state.reach : -state.reach)
        }
        // Lit in a tenth of a second, out in a little over half of that.
        let brightens = state.lit != nil && state.lightID == state.lit
        state.light = brightens ? min(state.light + time * 10, 1) : max(state.light - time * 18, 0)
        Self.spring(&state.position, &state.velocity, to: state.target, stiffness: state.isHeld ? 30 : 11, time: time)
        if !state.isSpinHeld { Self.spring(&state.spin, &state.spinVelocity, to: 0, stiffness: 8, time: time) }
    }

    /// One frame of a critically damped spring, solved exactly so it stays stable at any frame rate.
    private static func spring(_ value: inout CGFloat, _ velocity: inout CGFloat, to target: CGFloat, stiffness: CGFloat, time: CGFloat) {
        let offset = value - target
        let push = velocity + stiffness * offset
        let decay = exp(-stiffness * time)
        value = target + (offset + push * time) * decay
        velocity = (velocity - stiffness * push * time) * decay
        if abs(value - target) < 0.0005, abs(velocity) < 0.005 {
            value = target
            velocity = 0
        }
    }
}

final class BoxFlowView: SCNView {
    var canLaunch = true
    var onSelect: (Game.ID) -> Void = { _ in }
    var onLaunch: (Game.ID) -> Void = { _ in }
    var onReveal: (Game.ID) -> Void = { _ in }
    var onDrawn: () -> Void = {}

    /// How far the view is with its first boxes. Until they are on screen and have faded in, only those in view are
    /// built, so they are ready sooner and nothing else is uploaded during the fade.
    private enum Opening { case building, drawing, fading, done }
    private var opening = Opening.building

    /// A box in the scene or on its way there.
    private struct Slot {
        var content: GameBoxContent
        var node: SCNNode?
        var size = BoxSize(width: BoxFlowLayout.usualWidth, height: 0, depth: 0)
        var task: Task<Void, Never>?
    }

    private var games: [Game] = []
    private var indexes: [Game.ID: Int] = [:]
    private var slots: [Game.ID: Slot] = [:]
    /// The last selection this view was given or reported, so its own reports coming back don't move the row.
    private var selectedID: Game.ID?

    private let stage: BoxFlowStage
    private enum Drag { case spin, row }
    private var drag: Drag?
    private var dragged = false
    /// The turn asked for by the hand on the box in the middle, before the box resists.
    private var pull: CGFloat = 0
    private var scrollEnd: DispatchWorkItem?

    /// Boxes on each side of the middle that are built ahead: those in view and two more, so a wide window has no
    /// empty ends. The ones past `keepReach` are let go.
    private var buildReach = BoxFlowView.leastReach
    private var keepReach: Int { buildReach + 4 }
    private static let leastReach = 9
    private let pointsPerGame: CGFloat = 90

    init() {
        stage = BoxFlowStage(reach: Self.leastReach)
        super.init(frame: .zero, options: nil)
        scene = BoxFlowLayout.makeScene()
        pointOfView = scene?.rootNode.childNode(withName: "camera", recursively: false)
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        autoenablesDefaultLighting = false
        allowsCameraControl = false
        stage.onMiddle = { [weak self] in self?.fill() }
        stage.onRest = { [weak self] in
            guard let self, self.stage.update({ $0.isSettled }) else { return }
            self.rendersContinuously = false
        }
        stage.onDrawn = { [weak self] in self?.finishOpening() }
        delegate = stage
        // A window out of sight draws no frames, and the switch must not wait for them forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.finishOpening() }
    }

    /// Asks the stage to tell when the boxes in view are drawn, once they are all built.
    private func checkOpening() {
        guard opening == .building, frame.width > 0, frame.height > 0 else { return }
        let middle = Int(stage.update { $0.position }.rounded())
        for index in middle - openingReach...middle + openingReach where games.indices.contains(index) {
            if slots[games[index].id]?.node == nil { return }
        }
        opening = .drawing
        // The box in the middle has its light from the first frame, so it fades in with the row.
        if let selectedID, slots[selectedID]?.node != nil {
            tintAura()
            stage.update { state in
                state.lit = selectedID
                state.lightID = selectedID
                state.light = 1
            }
        }
        // The first frame puts the boxes in the scene, and the second one is drawn once the first is on its way.
        stage.update { $0.framesToDrawn = 2 }
        wake()
    }

    private func finishOpening() {
        guard opening == .building || opening == .drawing else { return }
        opening = .fading
        onDrawn()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.opening = .done
            self.fill()
        }
    }

    /// The boxes in view on each side, and one more since a narrow box in the middle lets the others closer.
    private var openingReach: Int { min(BoxFlowLayout.visibleReach(in: frame.size) + 1, buildReach) }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        guard changed, newSize.width > 0, newSize.height > 0 else { return }
        pointOfView?.camera?.fieldOfView = BoxFlowLayout.fieldOfView(height: newSize.height)
        let reach = max(Self.leastReach, BoxFlowLayout.visibleReach(in: newSize) + 2)
        if reach != buildReach {
            buildReach = reach
            stage.update { $0.reach = CGFloat(reach) }
        }
        if !games.isEmpty { fill() }
        checkOpening()
        wake()
    }

    func show(_ newGames: [Game], selectedID newSelection: Game.ID?) {
        let changed = newGames != games
        if changed {
            games = newGames
            indexes = Dictionary(newGames.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        guard changed || newSelection != selectedID else { return checkOpening() }
        let isFirst = selectedID == nil
        let moved = newSelection != selectedID
        selectedID = newSelection
        let last = CGFloat(max(games.count - 1, 0))
        let index = newSelection.flatMap { indexes[$0] }
        let jumps = isFirst || (changed && !moved) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        scrollEnd?.cancel()
        stage.update { state in
            state.isHeld = false
            if let index {
                state.target = CGFloat(index)
                if jumps { state.jump(to: CGFloat(index)) }
            } else {
                // The selected game is filtered out. The row shows the one nearest to where it was, still not selected.
                state.jump(to: min(max(state.target.rounded(), 0), last))
            }
            if moved {
                state.spin = 0
                state.spinVelocity = 0
            }
        }
        fill()
        wake()
    }

    func stop() {
        rendersContinuously = false
        scrollEnd?.cancel()
        slots.values.forEach { $0.task?.cancel() }
    }

    // MARK: Boxes

    /// Builds the boxes near the middle and lets the far ones go.
    private func fill() {
        // The size tells which boxes are in view.
        guard frame.width > 0, frame.height > 0 else { return }
        let middle = Int(stage.update { $0.position }.rounded())
        for (id, slot) in slots {
            if let index = indexes[id], abs(index - middle) <= keepReach { continue }
            slot.task?.cancel()
            slots[id] = nil
        }
        // From the middle out, so the boxes in view come first.
        for step in 0...(opening == .done ? buildReach : openingReach) {
            for index in step == 0 ? [middle] : [middle + step, middle - step] where games.indices.contains(index) {
                prepare(games[index])
            }
        }
        arrange()
    }

    /// Hands the stage the boxes that are ready, each at its game's place in the row.
    private func arrange() {
        var boxes: [Game.ID: BoxFlowStage.Box] = [:]
        for (id, slot) in slots {
            guard let node = slot.node, let index = indexes[id] else { continue }
            boxes[id] = BoxFlowStage.Box(node: node, size: slot.size, index: index)
        }
        stage.update { $0.boxes = boxes }
        checkOpening()
    }

    private func upload(_ box: GameBox.Built) async {
        await withCheckedContinuation { continuation in
            prepare([box.node]) { _ in continuation.resume() }
        }
    }

    private func prepare(_ game: Game) {
        let content = GameBoxContent(game: game)
        guard slots[game.id]?.content != content else { return }
        slots[game.id]?.task?.cancel()
        // An edited game keeps its old box until the new one is ready.
        let old = slots[game.id]?.node
        let size = slots[game.id]?.size ?? BoxSize(width: BoxFlowLayout.usualWidth, height: 0, depth: 0)
        let task = Task { [weak self] in
            let built = await Task.detached(priority: .userInitiated) { GameBox.build(content) }.value
            // Its textures go to the graphics card before it joins the scene, so the row doesn't stutter as it appears.
            await self?.upload(built)
            guard !Task.isCancelled, let self, self.slots[game.id]?.content == content else { return }
            built.node.name = game.id
            self.slots[game.id]?.node = built.node
            self.slots[game.id]?.size = built.size
            self.slots[game.id]?.task = nil
            self.arrange()
            self.wake()
        }
        slots[game.id] = Slot(content: content, node: old, size: size, task: task)
    }

    // MARK: Motion

    /// Frames are drawn from here until the stage reports it is at rest.
    private func wake() {
        rendersContinuously = true
    }

    /// Moves the row by hand, a little past its ends at most, and selects the game that reaches the middle.
    private func scrub(by amount: CGFloat) {
        guard !games.isEmpty else { return }
        let end = CGFloat(games.count) - 0.6
        let target = stage.update { state in
            state.isHeld = true
            state.lit = nil
            state.target = min(max(state.target + amount, -0.4), end)
            return state.target
        }
        select(Int(target.rounded()))
        wake()
    }

    /// Lets the row come to rest on the nearest game.
    private func settle() {
        let last = CGFloat(max(games.count - 1, 0))
        stage.update { state in
            state.isHeld = false
            state.target = min(max(state.target.rounded(), 0), last)
        }
        wake()
    }

    private func select(_ index: Int) {
        guard games.indices.contains(index), games[index].id != selectedID else { return }
        selectedID = games[index].id
        onSelect(games[index].id)
    }

    private func go(to index: Int) {
        let jumps = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        stage.update { state in
            state.isHeld = false
            state.target = CGFloat(index)
            if jumps { state.jump(to: CGFloat(index)) }
        }
        select(index)
        wake()
    }

    /// Lights the box in the middle or on its way there, as selected, or puts the light out.
    private func light(_ id: Game.ID?) {
        if id != nil { tintAura() }
        stage.update { $0.lit = id }
        wake()
    }

    private func tintAura() {
        effectiveAppearance.performAsCurrentDrawingAppearance { stage.aura.setTint(.controlAccentColor) }
    }

    /// The game the row rests on or is headed to.
    private var headed: Int { Int(stage.update { $0.target }.rounded()) }

    // MARK: Events

    private func index(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        for hit in hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue]) {
            var node: SCNNode? = hit.node
            while let current = node {
                if current.name == GameBox.reflectionName { break }
                if let name = current.name, let index = indexes[name] { return index }
                node = current.parent
            }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        dragged = false
        let hit = index(at: event)
        if event.clickCount == 2, let hit, games[hit].id == selectedID {
            onLaunch(games[hit].id)
            return
        }
        drag = hit != nil && hit == headed ? .spin : .row
        if drag == .spin {
            // Taken on its way back to the front, it goes on from there.
            pull = BoxFlowLayout.pull(forSpin: stage.update { state in
                state.isSpinHeld = true
                state.spinVelocity = 0
                return state.spin
            })
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        if !dragged, abs(event.deltaX) < 1 { return }
        dragged = true
        switch drag {
        case .spin:
            // Held near the limit, so a hand that went far past it doesn't have to come all the way back.
            let most = BoxFlowLayout.mostSpin * 2.5
            pull = min(max(pull + event.deltaX * 0.011, -most), most)
            let spin = BoxFlowLayout.spin(forPull: pull)
            stage.update { $0.spin = spin }
            wake()
        case .row:
            scrub(by: -event.deltaX / pointsPerGame)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let ended = drag
        drag = nil
        if ended == .row, !dragged {
            if let hit = index(at: event) {
                go(to: hit)
                light(games[hit].id)
            } else {
                light(nil)
            }
        } else if ended == .row {
            settle()
        } else if ended == .spin {
            stage.update { $0.isSpinHeld = false }
            if !dragged, games.indices.contains(headed) { light(games[headed].id) }
            wake()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        guard event.hasPreciseScrollingDeltas else {
            // A wheel moves by one game a notch.
            if delta != 0 { go(to: min(max(headed + (delta > 0 ? -1 : 1), 0), max(games.count - 1, 0))) }
            return
        }
        scrollEnd?.cancel()
        if delta != 0 { scrub(by: -delta / pointsPerGame) }
        // Momentum events follow a lifted finger, so the row rests only once they stop too.
        let end = DispatchWorkItem { [weak self] in self?.settle() }
        scrollEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: end)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let index = index(at: event) else { return nil }
        let game = games[index]
        go(to: index)
        let menu = NSMenu()
        menu.autoenablesItems = false
        let play = NSMenuItem(title: "Play", action: #selector(playFromMenu), keyEquivalent: "")
        play.isEnabled = canLaunch
        let reveal = NSMenuItem(title: "Show in Finder", action: #selector(revealFromMenu), keyEquivalent: "")
        for item in [play, reveal] {
            item.target = self
            item.representedObject = game.id
            menu.addItem(item)
        }
        return menu
    }

    @objc private func playFromMenu(_ item: NSMenuItem) {
        if let id = item.representedObject as? Game.ID { onLaunch(id) }
    }

    @objc private func revealFromMenu(_ item: NSMenuItem) {
        if let id = item.representedObject as? Game.ID { onReveal(id) }
    }
}
