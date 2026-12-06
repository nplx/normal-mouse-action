import AppKit

enum StatusBarIcon: String {
    case active = "StatusMouse"
    case inactive = "StatusMouseDisabled"

    func image(in bundle: Bundle = .main) -> NSImage? {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        for scale in 1...3 {
            guard let url = bundle.url(forResource: "\(rawValue)@\(scale)x", withExtension: "png"),
                  let data = try? Data(contentsOf: url),
                  let representation = NSBitmapImageRep(data: data) else { continue }
            representation.size = size
            image.addRepresentation(representation)
        }
        guard !image.representations.isEmpty else { return nil }
        image.isTemplate = true
        return image
    }
}
