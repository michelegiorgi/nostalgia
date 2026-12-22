import AppKit
import CoreText
import ImageIO
import SceneKit

/// What a box is built from. Two equal contents give the same box.
struct GameBoxContent: Hashable, Sendable {
    var system: GameSystem
    var cover: String?
    var title: String
    var details: [String]

    init(game: Game) {
        system = game.system
        cover = game.cover
        title = game.title
        var names: [String] = []
        for name in [game.details.developer, game.details.publisher].compactMap({ $0 }) where !names.contains(name) {
            names.append(name)
        }
        details = names + [game.details.genre, game.year.map(String.init)].compactMap { $0 }
    }
}

/// The packaging a system's games were sold in. One unit is a centimeter.
private struct Packaging {
    enum Kind {
        /// A printed cardboard box, its art running to every edge.
        case cardboard
        /// A plastic case that opens like a book, with the art behind its clear sleeve.
        case sleeve(corner: CGFloat)
        /// A disc case with a clear lid and a flat strip of plastic along the hinge.
        case jewel
    }

    var kind: Kind
    var height: CGFloat
    var depth: CGFloat
    /// The art's width over its height, used only without a cover.
    var ratio: CGFloat
    var plastic = NSColor(white: 0.03, alpha: 1)
    /// The printed spine; nil continues the cover's leading edge.
    var spine: NSColor?

    /// Saturn games came in a tall case or, in Japan, in a square one, so the cover decides.
    static func of(_ system: GameSystem, coverRatio: CGFloat?) -> Packaging {
        let black = NSColor(white: 0.05, alpha: 1)
        let white = NSColor(white: 0.83, alpha: 1)
        switch system {
        case .playstation:
            return Packaging(kind: .jewel, height: 12.5, depth: 1.7, ratio: 1, spine: black)
        case .dreamcast:
            return Packaging(kind: .jewel, height: 12.5, depth: 1.7, ratio: 1,
                             plastic: NSColor(srgbRed: 0.05, green: 0.2, blue: 0.52, alpha: 1), spine: white)
        case .saturn where (coverRatio ?? 0.7) > 0.85:
            return Packaging(kind: .jewel, height: 12.5, depth: 1.1, ratio: 1, spine: black)
        case .saturn:
            return Packaging(kind: .sleeve(corner: 0.35), height: 19, depth: 2.2, ratio: 0.65, spine: black)
        case .playstation2, .gamecube:
            return Packaging(kind: .sleeve(corner: 0.45), height: 19, depth: 1.5, ratio: 0.71, spine: black)
        case .wii:
            return Packaging(kind: .sleeve(corner: 0.45), height: 19, depth: 1.5, ratio: 0.71, plastic: white, spine: white)
        case .megaDrive:
            return Packaging(kind: .sleeve(corner: 0.7), height: 18.3, depth: 2.7, ratio: 0.71, spine: black)
        case .masterSystem:
            return Packaging(kind: .sleeve(corner: 0.7), height: 18.3, depth: 2.7, ratio: 0.71, plastic: white, spine: white)
        case .nintendo64:
            return Packaging(kind: .cardboard, height: 13.4, depth: 3, ratio: 1.4)
        case .snes:
            return Packaging(kind: .cardboard, height: 12.7, depth: 2.8, ratio: 1.42)
        // Arcade games had no box, so they get the one of the NES.
        case .nes, .arcade:
            return Packaging(kind: .cardboard, height: 17.8, depth: 2.3, ratio: 0.72)
        }
    }
}

/// How much room a finished box takes.
struct BoxSize: Sendable {
    var width: CGFloat
    var height: CGFloat
    var depth: CGFloat
}

/// Builds the 3D box of a game: its node stands on the origin, facing forward.
enum GameBox {
    /// A finished box, handed from the task that built it to the view.
    struct Built: @unchecked Sendable {
        let node: SCNNode
        let size: BoxSize
    }

    static let reflectionName = "reflection"
    private static let clearName = "clear"

    static func build(_ content: GameBoxContent) -> Built {
        let cover = content.cover.flatMap(coverImage)
        let coverRatio = cover.map { CGFloat($0.width) / CGFloat($0.height) }
        let packaging = Packaging.of(content.system, coverRatio: coverRatio)
        // The art is never cropped or stretched: the box takes the cover's shape. Its longer side stays the real one,
        // so an upright cover for a system with wide boxes is still as tall as those boxes are wide.
        let ratio = min(max(coverRatio ?? packaging.ratio, 0.45), 2.2)
        let longer = max(packaging.height, packaging.height * packaging.ratio)
        // Smaller boxes are brought closer to the tall cases, so a disc case is not lost beside one.
        let scale = pow(19 / longer, 0.5)
        let art = ratio >= 1
            ? CGSize(width: longer, height: longer / ratio)
            : CGSize(width: longer * ratio, height: longer)

        let edge = cover.flatMap(leadingEdge)
        let print = Printer(content: content, cover: cover, edge: edge, paper: packaging.spine)
        let box = SCNNode()
        switch packaging.kind {
        case .cardboard: addCardboard(to: box, art: art, depth: packaging.depth, print: print)
        case .sleeve(let corner): addSleeve(to: box, art: art, corner: corner, packaging: packaging, print: print)
        case .jewel: addJewel(to: box, art: art, packaging: packaging, print: print)
        }
        // Built around its center; set on the floor here.
        let bounds = box.boundingBox
        box.scale = SCNVector3(scale, scale, scale)
        box.position.y = -bounds.min.y * scale

        let standing = SCNNode()
        standing.addChildNode(box)
        standing.addChildNode(reflection(of: box))
        standing.addChildNode(shadow(width: (bounds.max.x - bounds.min.x) * scale, depth: (bounds.max.z - bounds.min.z) * scale))
        return Built(node: standing, size: BoxSize(
            width: (bounds.max.x - bounds.min.x) * scale,
            height: (bounds.max.y - bounds.min.y) * scale,
            depth: (bounds.max.z - bounds.min.z) * scale
        ))
    }

    // MARK: Boxes

    private static func addCardboard(to box: SCNNode, art: CGSize, depth: CGFloat, print: Printer) {
        let shape = SCNBox(width: art.width, height: art.height, length: depth, chamferRadius: 0.07)
        shape.chamferSegmentCount = 3
        let side = CGSize(width: depth, height: art.height)
        let top = CGSize(width: art.width, height: depth)
        let spine = printed(print.spine(side), gloss: 0.35)
        let cap = printed(print.cap(top), gloss: 0.35)
        shape.materials = [printed(print.front(art), gloss: 0.35), spine, printed(print.back(art), gloss: 0.35), spine, cap, cap]
        box.addChildNode(SCNNode(geometry: shape))
    }

    private static func addSleeve(to box: SCNNode, art: CGSize, corner: CGFloat, packaging: Packaging, print: Printer) {
        let rim: CGFloat = 0.28
        let size = CGSize(width: art.width + rim * 1.5, height: art.height + rim * 2)
        let depth = packaging.depth
        let shell = plastic(packaging.plastic, roughness: 0.38)
        let seam: CGFloat = 0.07
        // Two halves that meet at a seam, held together by the spine.
        let half = (depth - seam) / 2
        for z in [half / 2 + seam / 2, -half / 2 - seam / 2] {
            let node = SCNNode(geometry: slab(size, depth: half, corner: corner, squareLeading: true, material: shell))
            node.position.z = z
            box.addChildNode(node)
        }
        // What shows in the seam. Its corners are round too, or they would stick out of the case's.
        let core = slab(
            CGSize(width: size.width - 0.3, height: size.height - 0.3), depth: depth - 0.2, corner: max(corner - 0.15, 0.05),
            squareLeading: true, material: plastic(packaging.plastic.blended(withFraction: 0.5, of: .black) ?? .black, roughness: 0.8)
        )
        box.addChildNode(SCNNode(geometry: core))
        let hinge = SCNBox(width: 0.3, height: size.height - 0.04, length: depth - 0.12, chamferRadius: 0.05)
        hinge.materials = [shell]
        let hingeNode = SCNNode(geometry: hinge)
        hingeNode.position.x = -size.width / 2 + 0.14
        box.addChildNode(hingeNode)

        // The sleeve's paper, under clear plastic. It sits closer to the spine than to the opening.
        // Its corners on the opening's side follow the case's, an even rim apart; on the back that side is the left one.
        let artX = -size.width / 2 + rim * 0.5 + art.width / 2
        let round = max(corner - rim, 0)
        addSheet(to: box, print.front(art), size: art, position: SCNVector3(artX, 0, depth / 2 + 0.012), yaw: 0, right: round)
        addSheet(to: box, print.back(art), size: art, position: SCNVector3(artX, 0, -depth / 2 - 0.012), yaw: .pi, left: round)
        let spine = CGSize(width: depth - 0.3, height: art.height)
        addSheet(to: box, print.spine(spine), size: spine, position: SCNVector3(-size.width / 2 - 0.022, 0, 0), yaw: -.pi / 2)
    }

    private static func addJewel(to box: SCNNode, art: CGSize, packaging: Packaging, print: Printer) {
        let strip: CGFloat = 1.25
        // The clear shell's rim, on the edges of every face and between the strip and the booklet.
        let rim: CGFloat = 0.2
        // What is inside runs under the rim almost to its outer edge, and shows through it.
        let margin: CGFloat = 0.06
        let size = CGSize(width: strip + rim + art.width + margin, height: art.height + margin * 2)
        let depth = packaging.depth
        // How far the booklet and the strip lie below the front.
        let recess: CGFloat = 0.13
        let trayDepth = depth - recess - 0.04 - margin
        let trayZ = (margin - recess - 0.04) / 2
        let tray = SCNNode(geometry: slab(
            CGSize(width: size.width - margin * 2, height: size.height - margin * 2), depth: trayDepth, corner: 0.05,
            material: plastic(packaging.plastic, roughness: 0.3)
        ))
        tray.position.z = trayZ
        box.addChildNode(tray)

        // The strip beside the hinge: flat, plain plastic, level with the booklet. It runs under the lid's edge beside it.
        let left = -size.width / 2
        let bandWidth = strip + rim - margin
        let band = SCNBox(width: bandWidth, height: art.height, length: 0.06, chamferRadius: 0)
        band.materials = [plastic(packaging.plastic, roughness: 0.3)]
        let bandNode = SCNNode(geometry: band)
        bandNode.position = SCNVector3(left + margin + bandWidth / 2, 0, depth / 2 - recess - 0.03)
        box.addChildNode(bandNode)
        let edge = SCNShape(
            path: NSBezierPath(rect: CGRect(x: -rim / 2, y: -size.height / 2 + rim, width: rim, height: size.height - rim * 2)),
            extrusionDepth: 0.2
        )
        edge.chamferRadius = shellBevel
        edge.materials = [clearPlastic()]
        let edgeNode = SCNNode(geometry: edge)
        edgeNode.position = SCNVector3(left + strip + rim / 2, 0, depth / 2 - 0.1)
        edgeNode.name = clearName
        edgeNode.renderingOrder = 9
        box.addChildNode(edgeNode)

        let artX = size.width / 2 - margin - art.width / 2
        addSheet(to: box, print.booklet(art), size: art, position: SCNVector3(artX, 0, depth / 2 - recess), yaw: 0)
        let back = CGSize(width: size.width - margin * 2, height: art.height)
        addSheet(to: box, print.back(back), size: back, position: SCNVector3(0, 0, -depth / 2 + margin - 0.015), yaw: .pi)
        let spine = CGSize(width: depth - margin * 2, height: art.height)
        for side in [CGFloat(-1), 1] {
            addSheet(to: box, print.spine(spine), size: spine,
                     position: SCNVector3(side * (size.width / 2 - margin + 0.015), 0, 0), yaw: side * .pi / 2)
        }

        // One clear shell around it all, so two faces share the rim on the edge where they meet. It has no panes:
        // one over the cover, however faint, grayed its blacks.
        let shell = SCNNode(geometry: clearShell(width: size.width, height: size.height, depth: depth, rim: rim))
        shell.name = clearName
        shell.renderingOrder = 10
        box.addChildNode(shell)
    }

    private static let shellBevel: CGFloat = 0.065

    /// The edges of a box as a single piece: a flat rim around each face, a bevel on each edge, and an opening
    /// in the middle of each face that slopes in.
    private static func clearShell(width: CGFloat, height: CGFloat, depth: CGFloat, rim: CGFloat) -> SCNGeometry {
        let half = SIMD3<Float>(Float(width / 2), Float(height / 2), Float(depth / 2))
        let bevel = Float(shellBevel), rim = Float(rim)
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], indices: [Int32] = []

        func add(_ corners: [SIMD3<Float>], facing direction: SIMD3<Float>) {
            let normal = simd_normalize(direction)
            let turn = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
            let ordered = simd_dot(turn, normal) < 0 ? corners.reversed() : corners
            let first = Int32(points.count)
            for corner in ordered {
                points.append(SCNVector3(corner))
                normals.append(SCNVector3(normal))
            }
            for next in 1..<Int32(ordered.count - 1) { indices += [first, first + next, first + next + 1] }
        }
        func axis(_ index: Int, _ sign: Float) -> SIMD3<Float> {
            var vector = SIMD3<Float>.zero
            vector[index] = sign
            return vector
        }

        for face in 0..<3 {
            let across = (face + 1) % 3, along = (face + 2) % 3
            for sign in [Float(-1), 1] {
                let out = axis(face, sign)
                // A point of this face, `inset` from the two edges it is near and `sunk` below the surface.
                func point(_ a: Float, _ b: Float, inset: Float, sunk: Float) -> SIMD3<Float> {
                    out * (half[face] - sunk) + axis(across, a * (half[across] - inset)) + axis(along, b * (half[along] - inset))
                }
                for (outward, ends) in [
                    (axis(across, 1), [(Float(1), Float(-1)), (1, 1)]), (axis(across, -1), [(-1, -1), (-1, 1)]),
                    (axis(along, 1), [(-1, 1), (1, 1)]), (axis(along, -1), [(-1, -1), (1, -1)]),
                ] {
                    func band(from: (inset: Float, sunk: Float), to: (inset: Float, sunk: Float), facing: SIMD3<Float>) {
                        add([
                            point(ends[0].0, ends[0].1, inset: from.inset, sunk: from.sunk),
                            point(ends[1].0, ends[1].1, inset: from.inset, sunk: from.sunk),
                            point(ends[1].0, ends[1].1, inset: to.inset, sunk: to.sunk),
                            point(ends[0].0, ends[0].1, inset: to.inset, sunk: to.sunk),
                        ], facing: facing)
                    }
                    band(from: (bevel, 0), to: (rim - bevel, 0), facing: out)
                    band(from: (rim - bevel, 0), to: (rim, bevel), facing: out - outward)
                    band(from: (rim, bevel), to: (rim, 0.2), facing: -outward)
                }
            }
            // The four edges that run along this axis, each a single bevel.
            for a in [Float(-1), 1] {
                for b in [Float(-1), 1] {
                    func point(_ end: Float, _ insetA: Float, _ insetB: Float) -> SIMD3<Float> {
                        axis(face, end * (half[face] - bevel)) + axis(across, a * (half[across] - insetA)) + axis(along, b * (half[along] - insetB))
                    }
                    add([point(-1, 0, bevel), point(1, 0, bevel), point(1, bevel, 0), point(-1, bevel, 0)],
                        facing: axis(across, a) + axis(along, b))
                }
            }
        }
        for x in [Float(-1), 1] {
            for y in [Float(-1), 1] {
                for z in [Float(-1), 1] {
                    let sign = SIMD3<Float>(x, y, z), inner = half - bevel
                    add((0..<3).map { index in
                        var corner = inner
                        corner[index] = half[index]
                        return corner * sign
                    }, facing: sign)
                }
            }
        }
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        geometry.materials = [clearPlastic()]
        return geometry
    }

    // MARK: Parts

    /// `left` and `right` round the two corners on that side of the sheet, as it is seen from its front.
    private static func addSheet(
        to box: SCNNode, _ image: CGImage?, size: CGSize, position: SCNVector3, yaw: CGFloat,
        left: CGFloat = 0, right: CGFloat = 0
    ) {
        let sheet = left > 0 || right > 0
            ? roundedSheet(size, left: left, right: right)
            : SCNPlane(width: size.width, height: size.height)
        sheet.materials = [printed(image, gloss: 1)]
        let node = SCNNode(geometry: sheet)
        node.position = position
        node.eulerAngles.y = yaw
        box.addChildNode(node)
    }

    /// A flat sheet that keeps the image where a plane has it, only without its corners.
    private static func roundedSheet(_ size: CGSize, left: CGFloat, right: CGFloat) -> SCNGeometry {
        let w = size.width / 2, h = size.height / 2
        var outline: [CGPoint] = []
        // Counterclockwise from the bottom right corner.
        for (x, y, radius, start) in [(w, -h, right, -90.0), (w, h, right, 0), (-w, h, left, 90), (-w, -h, left, 180)] {
            let center = CGPoint(x: x - (x < 0 ? -radius : radius), y: y - (y < 0 ? -radius : radius))
            let steps = radius > 0 ? 12 : 0
            for step in 0...steps {
                let angle = (start + 90 * Double(step) / Double(max(steps, 1))) * .pi / 180
                outline.append(CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
            }
        }
        let points = [CGPoint.zero] + outline
        let count = Int32(outline.count)
        let indices: [Int32] = (0..<count).flatMap { index -> [Int32] in [0, index + 1, (index + 1) % count + 1] }
        return SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: points.map { SCNVector3($0.x, $0.y, 0) }),
                SCNGeometrySource(normals: points.map { _ in SCNVector3(0, 0, 1) }),
                SCNGeometrySource(textureCoordinates: points.map { CGPoint(x: $0.x / size.width + 0.5, y: 0.5 - $0.y / size.height) }),
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
    }

    /// A flat block with rounded corners and softened edges.
    private static func slab(
        _ size: CGSize, depth: CGFloat, corner: CGFloat, squareLeading: Bool = false, material: SCNMaterial
    ) -> SCNGeometry {
        let w = size.width / 2, h = size.height / 2
        let leading = squareLeading ? min(corner, 0.08) : corner
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: -h))
        path.appendArc(from: NSPoint(x: w, y: -h), to: NSPoint(x: w, y: 0), radius: corner)
        path.appendArc(from: NSPoint(x: w, y: h), to: NSPoint(x: 0, y: h), radius: corner)
        path.appendArc(from: NSPoint(x: -w, y: h), to: NSPoint(x: -w, y: 0), radius: leading)
        path.appendArc(from: NSPoint(x: -w, y: -h), to: NSPoint(x: 0, y: -h), radius: leading)
        path.close()
        path.flatness = 0.01
        let shape = SCNShape(path: path, extrusionDepth: depth)
        shape.chamferRadius = min(0.06, depth / 4)
        shape.materials = [material]
        return shape
    }

    private static func plastic(_ color: NSColor, roughness: CGFloat) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.roughness.contents = roughness
        material.metalness.contents = 0.0
        return material
    }

    /// Clear plastic: a faint veil where it faces the eye, a dark line where it is seen at a slant, and white glints on
    /// the bevels turned to the light. The glints are added to what is behind, so they show over any color.
    /// A physically based material stays opaque here whatever its transparency.
    private static func clearPlastic() -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = NSColor.white
        material.writesToDepthBuffer = false
        material.shaderModifiers = [.fragment: """
            #pragma transparent
            #pragma body
            float3 n = normalize(_surface.normal);
            float slant = 1.0 - saturate(abs(dot(n, normalize(_surface.view))));
            float3 above = normalize(float3(-0.45, 0.75, 0.6));
            float3 below = normalize(float3(0.6, -0.7, 0.5));
            float glint = 0.7 * pow(saturate(dot(n, above)), 6.0) + 0.35 * pow(saturate(dot(n, below)), 7.0);
            float edge = smoothstep(0.12, 0.8, slant);
            float body = 0.16 + 0.34 * edge;
            float3 light = float3(0.45 * 0.16 * (1.0 - edge) + 0.05 * edge + glint);
            _output.color = float4(light, saturate(body + glint));
            """]
        return material
    }

    /// Takes back what the studio in `CoverFlowLayout` adds to a print facing forward, 1.24 times its light and a haze of
    /// 0.0135, so a cover has its image's own colors there. Measured with gray covers; to be measured again if the lights change.
    private static let trueColors = "_output.color.rgb = max(_output.color.rgb - 0.0135, 0.0) / 1.24;"

    /// Printed paper; `gloss` is how much of a clear coat lies over it.
    private static func printed(_ image: CGImage?, gloss: CGFloat) -> SCNMaterial {
        let material = plastic(NSColor(white: 0.3, alpha: 1), roughness: 0.75)
        if let image {
            material.diffuse.contents = image
            material.diffuse.mipFilter = .linear
            material.diffuse.maxAnisotropy = 8
        }
        material.clearCoat.contents = gloss
        material.clearCoatRoughness.contents = 0.12
        material.shaderModifiers = [.fragment: trueColors]
        return material
    }

    // MARK: Floor

    /// The box upside down under the floor, fading with depth. It replaces what is behind it, alpha included,
    /// so its parts don't show through each other and the window's own background shows through the fade.
    /// The color is linear here and the window blends it once encoded, so it fades by the power that encoding undoes.
    private static func reflection(of box: SCNNode) -> SCNNode {
        let copy = box.clone()
        copy.enumerateHierarchy { node, _ in
            if node.name == clearName {
                node.isHidden = true
                return
            }
            guard let geometry = node.geometry?.copy() as? SCNGeometry else { return }
            geometry.materials = geometry.materials.map { material in
                let faded = material.copy() as! SCNMaterial
                faded.blendMode = .replace
                let colors = material.shaderModifiers?[.fragment] ?? ""
                faded.shaderModifiers = [.fragment: colors + "\n" + """
                    float4 world = scn_frame.inverseViewTransform * float4(_surface.position, 1.0);
                    float fade = saturate(1.0 + world.y / 7.0);
                    fade = 0.34 * fade * fade;
                    _output.color = float4(_output.color.rgb * pow(fade, 2.2), fade);
                    """]
                return faded
            }
            node.geometry = geometry
        }
        let mirror = SCNNode()
        mirror.name = reflectionName
        mirror.scale = SCNVector3(1, -1, 1)
        mirror.addChildNode(copy)
        return mirror
    }

    private static func shadow(width: CGFloat, depth: CGFloat) -> SCNNode {
        let plane = SCNPlane(width: width + 3, height: depth + 3)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = shadowImage
        material.writesToDepthBuffer = false
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.name = reflectionName
        node.eulerAngles.x = -.pi / 2
        node.position.y = 0.01
        node.renderingOrder = 5
        return node
    }

    private static let shadowImage: CGImage? = {
        let side = 128
        guard let context = bitmap(width: side, height: side) else { return nil }
        // Soft on every edge: the product of two smooth falloffs, drawn pixel by pixel.
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        func falloff(_ i: Int) -> CGFloat {
            let t = min(CGFloat(min(i, side - 1 - i)) / CGFloat(side) * 3.2, 1)
            return t * t * (3 - 2 * t)
        }
        for y in 0..<side {
            for x in 0..<side {
                data[y * context.bytesPerRow + x * 4 + 3] = UInt8(120 * falloff(x) * falloff(y))
            }
        }
        return context.makeImage()
    }()

    // MARK: Images

    private static func coverImage(_ path: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// The cover's leading edge as a few soft bands, which a printed spine continues.
    private static func leadingEdge(_ cover: CGImage) -> CGImage? {
        guard let strip = cover.cropping(to: CGRect(x: 0, y: 0, width: max(1, cover.width / 25), height: cover.height)),
              let context = bitmap(width: 1, height: 4)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: 4))
        return context.makeImage()
    }

    fileprivate static func bitmap(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }
}

/// Draws what is printed on a box: the cover, the spine, the back, and the top.
private struct Printer {
    var content: GameBoxContent
    var cover: CGImage?
    var edge: CGImage?
    var paper: NSColor?

    private let pixelsPerUnit: CGFloat = 48

    func front(_ size: CGSize) -> CGImage? {
        draw(size) { context, rect in
            if let cover {
                context.draw(cover, in: rect)
            } else {
                fillBlank(context, rect)
                let ink = NSColor.white
                text(content.title, in: context, size: rect.width / 11, bold: true, color: ink, width: rect.width * 0.8,
                     top: CGPoint(x: rect.width * 0.1, y: rect.height * 0.86))
                text(content.system.title, in: context, size: rect.width / 20, bold: false, color: ink.withAlphaComponent(0.7),
                     width: rect.width * 0.8, top: CGPoint(x: rect.width * 0.1, y: rect.height * 0.12))
            }
        }
    }

    /// The cover under a disc case's rim, which shades its edges.
    func booklet(_ size: CGSize) -> CGImage? {
        guard let image = front(size), let context = GameBox.bitmap(width: image.width, height: image.height) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.draw(image, in: rect)
        let reach = 0.3 * pixelsPerUnit
        let shade = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 0.4), CGColor(gray: 0, alpha: 0)] as CFArray, locations: nil)!
        for (start, end) in [
            (CGPoint(x: 0, y: rect.maxY), CGPoint(x: 0, y: rect.maxY - reach)),
            (CGPoint(x: 0, y: 0), CGPoint(x: 0, y: reach * 0.6)),
            (CGPoint(x: 0, y: 0), CGPoint(x: reach, y: 0)),
            (CGPoint(x: rect.maxX, y: 0), CGPoint(x: rect.maxX - reach * 0.6, y: 0)),
        ] {
            context.drawLinearGradient(shade, start: start, end: end, options: [])
        }
        return context.makeImage()
    }

    /// The title reads from top to bottom, with the system's name at the foot.
    func spine(_ size: CGSize) -> CGImage? {
        draw(size) { context, rect in
            let light = fillSide(context, rect)
            let ink = light ? NSColor(white: 0.08, alpha: 1) : NSColor(white: 0.97, alpha: 1)
            context.translateBy(x: 0, y: rect.height)
            context.rotate(by: -.pi / 2)
            let margin = rect.height * 0.05
            let fontSize = min(rect.width * 0.5, rect.height * 0.055)
            let system = line(content.system.title, size: fontSize * 0.72, bold: false, color: ink.withAlphaComponent(0.75))
            let systemWidth = CTLineGetTypographicBounds(system, nil, nil, nil)
            let baseline = rect.width / 2
            context.textPosition = CGPoint(x: rect.height - margin - systemWidth, y: baseline - fontSize * 0.25)
            CTLineDraw(system, context)
            // A long title gets smaller, down to two thirds, before it is cut.
            let room = rect.height - margin * 3 - systemWidth
            let fullWidth = CTLineGetTypographicBounds(line(content.title, size: fontSize, bold: true, color: ink), nil, nil, nil)
            let titleSize = fontSize * min(1, max(room / max(fullWidth, 1) * 0.98, 0.66))
            let title = line(content.title, size: titleSize, bold: true, color: ink)
            let end = line("…", size: titleSize, bold: true, color: ink)
            context.textPosition = CGPoint(x: margin, y: baseline - titleSize * 0.35)
            CTLineDraw(CTLineCreateTruncatedLine(title, room, .end, end) ?? title, context)
        }
    }

    /// The top and the bottom of a cardboard box.
    func cap(_ size: CGSize) -> CGImage? {
        draw(size) { context, rect in
            if let cover, let strip = cover.cropping(to: CGRect(x: 0, y: 0, width: cover.width, height: max(1, cover.height / 25))),
               let small = GameBox.bitmap(width: 4, height: 1) {
                small.interpolationQuality = .high
                small.draw(strip, in: CGRect(x: 0, y: 0, width: 4, height: 1))
                context.interpolationQuality = .high
                if let bands = small.makeImage() { context.draw(bands, in: rect) }
            } else {
                fillBlank(context, rect)
            }
        }
    }

    /// The covers found are fronts only, so the back is the front, enlarged and dark, under the game's details.
    func back(_ size: CGSize) -> CGImage? {
        draw(size, sharpness: 0.7) { context, rect in
            if let cover {
                context.draw(softened(cover), in: rect)
                context.setFillColor(CGColor(gray: 0, alpha: 0.5))
                context.fill(rect)
            } else {
                fillBlank(context, rect)
            }
            let margin = rect.width * 0.09
            let width = rect.width - margin * 2
            let used = text(content.title, in: context, size: rect.width / 13, bold: true, color: .white, width: width,
                            top: CGPoint(x: margin, y: rect.height - margin))
            text(([content.system.title] + content.details).joined(separator: "\n"), in: context, size: rect.width / 24,
                 bold: false, color: NSColor(white: 1, alpha: 0.8), width: width,
                 top: CGPoint(x: margin, y: rect.height - margin - used - rect.width / 24))
        }
    }

    // MARK: Drawing

    /// The image out of focus: shrunk to a few pixels, then enlarged in steps so they don't show as squares.
    private func softened(_ image: CGImage) -> CGImage {
        var soft = image
        for side in [8, 16, 32, 64, 128] {
            guard let context = GameBox.bitmap(width: side, height: side) else { return soft }
            context.interpolationQuality = .high
            context.draw(soft, in: CGRect(x: 0, y: 0, width: side, height: side))
            soft = context.makeImage() ?? soft
        }
        return soft
    }

    private func draw(_ size: CGSize, sharpness: CGFloat = 1, _ body: (CGContext, CGRect) -> Void) -> CGImage? {
        let pixels = pixelsPerUnit * sharpness
        let rect = CGRect(x: 0, y: 0, width: (size.width * pixels).rounded(), height: (size.height * pixels).rounded())
        guard let context = GameBox.bitmap(width: max(1, Int(rect.width)), height: max(1, Int(rect.height))) else { return nil }
        context.interpolationQuality = .high
        body(context, rect)
        return context.makeImage()
    }

    /// Fills a spine and tells whether it came out light, so the text on it is dark.
    private func fillSide(_ context: CGContext, _ rect: CGRect) -> Bool {
        if let paper {
            context.setFillColor(paper.cgColor)
            context.fill(rect)
            return (paper.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) > 0.6
        }
        guard let edge else {
            fillBlank(context, rect)
            return false
        }
        context.draw(edge, in: rect)
        guard let pixel = GameBox.bitmap(width: 1, height: 1) else { return false }
        pixel.interpolationQuality = .high
        pixel.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let data = pixel.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        return 0.299 * Double(data[0]) + 0.587 * Double(data[1]) + 0.114 * Double(data[2]) > 150
    }

    private func fillBlank(_ context: CGContext, _ rect: CGRect) {
        context.setFillColor(CGColor(gray: 0.2, alpha: 1))
        context.fill(rect)
    }

    private func attributed(_ string: String, size: CGFloat, bold: Bool, color: NSColor) -> NSAttributedString {
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)!
        return NSAttributedString(string: string, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
        ])
    }

    private func line(_ string: String, size: CGFloat, bold: Bool, color: NSColor) -> CTLine {
        CTLineCreateWithAttributedString(attributed(string, size: size, bold: bold, color: color))
    }

    /// Draws wrapped text down from `top` and returns the height it took.
    @discardableResult
    private func text(
        _ string: String, in context: CGContext, size: CGFloat, bold: Bool, color: NSColor, width: CGFloat, top: CGPoint
    ) -> CGFloat {
        let setter = CTFramesetterCreateWithAttributedString(attributed(string, size: size, bold: bold, color: color))
        let limit = CGSize(width: width, height: top.y)
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, limit, nil)
        let rect = CGRect(x: top.x, y: top.y - ceil(fit.height), width: width, height: ceil(fit.height))
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: rect, transform: nil), nil), context)
        return rect.height
    }
}
