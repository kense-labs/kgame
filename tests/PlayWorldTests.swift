// A complete headless sweep of the native 3D presentation. No app activation,
// global event injection, or writes to the input projects are required.
import AppKit
import SceneKit
import CryptoKit

@main
enum PlayWorldTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let projects = URL(fileURLWithPath: CommandLine.arguments[1])
        let size = NSSize(width: 960, height: 540)
        let view = SCNView(frame: NSRect(origin: .zero, size: size))
        var digests = Set<Data>()
        let output = ProcessInfo.processInfo.environment["KGAME_RENDER_EVIDENCE"]
        for (index, name) in PlayRuntime.genres.enumerated() {
            try autoreleasepool {
                let game = try PlayRuntime(project: projects.appendingPathComponent("3d-" + name))
                let initial = game.initial
                let world = PlayWorld(view: view, genre: index, frame: initial)
                precondition(game.genre == index && initial.objects.count >= 2)
                precondition(view.scene!.rootNode.childNodes.filter { !$0.childNodes.isEmpty }.count == initial.objects.count)
                precondition(view.pointOfView!.camera?.usesOrthographicProjection == false)
                let frame = try game.step(frame: initial, mask: game.firstInput, steps: 4)
                world.update(frame, previous: initial, mix: 1)
                let before = view.pointOfView!.worldPosition
                SCNTransaction.flush()
                let original = view.snapshot()
                let digest = Data(SHA256.hash(data: original.tiffRepresentation!))
                precondition(digests.insert(digest).inserted, "Duplicate 3D view for " + name)
                @MainActor func export(_ image: NSImage, _ suffix: String) throws {
                    guard let output else { return }
                    let canvas = NSImage(size: size)
                    canvas.lockFocusFlipped(true)
                    image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1,
                               respectFlipped: true, hints: nil)
                    GenreCanvas.render(NSGraphicsContext.current!.cgContext,game,index,frame.state,ready:false,world:world)
                    canvas.unlockFocus()
                    let png = NSBitmapImageRep(data: canvas.tiffRepresentation!)!.representation(using:.png, properties:[:])!
                    try png.write(to: URL(fileURLWithPath:output).appendingPathComponent(name+suffix+".png"))
                }
                try export(original, "")
                world.moveCamera(dx: -57, dy: -42)
                SCNTransaction.flush()
                let rotated = view.snapshot()
                precondition(abs(view.pointOfView!.worldPosition.x-before.x) > 30)
                precondition(digest != Data(SHA256.hash(data: rotated.tiffRepresentation!)), "Static view: " + name)
                if [1,3,9,24,31,37].contains(index) { try export(rotated,"-orbit") }
                world.moveCamera(dx:0,dy:0,reset:true)
                precondition(abs(view.pointOfView!.worldPosition.x-before.x) < 0.1)
                print("PASS 3d-\(name) | \(frame.objects.count) meshes, camera orbit and reset")
                view.scene = nil
                view.pointOfView = nil
            }
        }
    }
}
