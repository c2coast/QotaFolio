import AppKit
import CoreImage
import Metal
import QuartzCore

// The painter of the pictures on a recording: a window that is never ordered in, and Core Animation's own renderer,
// which composites the window's layers inside this process as the window server does for a window on screen. So the
// panel's Liquid Glass is macOS's own, sampling the wallpaper laid under it.

/// A window no screen ever shows. It says it is the key window, so a field takes the focus as in a window a person opened.
/// Its depth is set where it is made: a window's own is the deepest screen's, and with no screen a field's text came out in
/// its other form, one step in 255 off.
final class UnseenWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    private let editor = OwnFieldEditor()
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        editor.instead(of: super.fieldEditor(createFlag, for: object))
    }
}

/// The same for the menu bar's panel, with `MenuBarPanel`'s own style.
final class UnseenPanel: NSPanel {
    override var isKeyWindow: Bool { true }
    /// Whether it says that it is on screen, which AppKit asks before it makes a window higher.
    var isSaidToBeVisible = false
    override var isVisible: Bool { isSaidToBeVisible || super.isVisible }
    private let editor = OwnFieldEditor()
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        editor.instead(of: super.fieldEditor(createFlag, for: object))
    }

    init(content: NSViewController) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        depthLimit = .twentyfourBitRGB
        contentViewController = content
    }
}

/// A window's own field editor, so that a field is drawn as in the first window of a process. SwiftUI gives every window one
/// editor, whose text keeps the pixels of the picture before. Drawn over them in another colour, it came out one step in 255
/// off on a display of one pixel a point, but not on one of two, nor once macOS, short of memory, had taken them back.
@MainActor final class OwnFieldEditor {
    private var editor: NSTextView?

    func instead(of shared: NSText?) -> NSText? {
        guard let shared = shared as? NSTextView else { return shared }
        if editor == nil { editor = type(of: shared).fieldEditor() }
        return editor
    }
}

@MainActor enum Paint {
    nonisolated static let scale = 2.0
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// How many paintings in a row, 60 ms apart, are the same as the one before once a picture is at rest. macOS changes the
    /// glass once more about 450 ms after its first frame, and a field's caret comes as late, so rest is longer than that.
    static let rest = 12

    /// Paints layers, the first at the back, into a PNG of `size` points. It paints again until the picture is at rest, so a
    /// view that is still loading is not caught half drawn, and says whether it came to rest.
    static func write(_ layers: [CALayer], size: CGSize, to file: URL, rest: Int = rest) async throws -> Bool {
        let picture = CALayer(), root = CALayer()
        picture.anchorPoint = .zero
        picture.bounds.size = size
        picture.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        layers.forEach(picture.addSublayer)
        root.frame = CGRect(x: 0, y: 0, width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        // Time stands still in the picture, so a spinner is painted at one angle.
        root.speed = 0
        root.addSublayer(picture)
        let canvas = try Canvas(root)
        var before = Data(), same = 0
        for _ in 0..<60 where same < rest {
            try await Task.sleep(for: .milliseconds(60))
            let now = canvas.paint()
            same = now == before ? same + 1 : 0
            before = now
        }
        try canvas.png().write(to: file)
        return same >= rest
    }

    /// Core Animation's renderer over one tree of layers, into one texture.
    @MainActor private struct Canvas {
        let renderer: CARenderer, texture: any MTLTexture, queue: any MTLCommandQueue

        init(_ root: CALayer) throws {
            let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(root.bounds.width),
                                                                 height: Int(root.bounds.height), mipmapped: false)
            shape.usage = [.renderTarget, .shaderRead]
            shape.storageMode = .shared
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let texture = device.makeTexture(descriptor: shape) else { throw CocoaError(.featureUnsupported) }
            (self.texture, self.queue) = (texture, queue)
            renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: space])
            renderer.layer = root
            renderer.bounds = root.frame
        }

        func paint() -> Data {
            // Given its layers anew, the renderer computes each painting whole. Left with them, it kept the blur of the
            // footer's glass from its first painting, and there the panel's glass under it is mostly, not always, a step off.
            let root = renderer.layer
            renderer.layer = nil
            renderer.layer = root
            CATransaction.flush()
            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
            // The queue runs in order, so once this empty buffer is done the frame is. Read sooner, the bytes are half a frame.
            let done = queue.makeCommandBuffer()
            done?.commit()
            done?.waitUntilCompleted()
            let row = texture.width * 4
            var bytes = Data(count: row * texture.height)
            bytes.withUnsafeMutableBytes {
                texture.getBytes($0.baseAddress!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
            }
            return bytes
        }

        func png() throws -> Data {
            guard let image = CIImage(mtlTexture: texture, options: [.colorSpace: space]),
                  let pixels = CIContext().createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space)
            else { throw CocoaError(.fileWriteUnknown) }
            let rep = NSBitmapImageRep(cgImage: pixels)
            // The size in points, so the file says it has two pixels a point, as a screenshot does.
            rep.size = NSSize(width: Double(pixels.width) / scale, height: Double(pixels.height) / scale)
            guard let png = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            return png
        }
    }
}

/// A desktop of 1440 by 900 points with macOS's own Sonoma wallpaper, and the part of it that README.md's pictures show.
enum Desktop {
    static let size = CGSize(width: 1440, height: 900)
    static let left = 600.0
    static let menuBar = 30.0

    /// The wallpaper filling the desktop, behind a picture whose top left is `left` points along the desktop's top edge.
    static func layer(dark: Bool, picture: CGSize) throws -> CALayer {
        let file = URL(filePath: "/System/Library/Desktop Pictures/Sonoma.heic")
        // The file's second image is the wallpaper's dark one. Both are square.
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, dark ? 1 : 0, nil)
        else { throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: file.path]) }
        let layer = CALayer(), side = max(size.width, size.height)
        layer.contents = image
        layer.frame = CGRect(x: -left, y: picture.height - (side + size.height) / 2, width: side, height: side)
        return layer
    }
}
