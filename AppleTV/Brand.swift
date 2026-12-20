import AppKit

let brand = "App Icon & Top Shelf Image"
let root = "Brand.xcassets"
let group = "\(root)/\(brand).brandassets"
func contents(_ directory: String, _ values: [String:Any]) throws {
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    var dict = values
    dict["info"] = ["author":"xcode","version":1] as [String:Any]
    try JSONSerialization.data(withJSONObject: dict).write(to: URL(fileURLWithPath: directory + "/Contents.json"))
}
func render(_ directory: String, width: Int, height: Int, layer: String) throws {
    var images = [[String:String]]()
    for scale in [1,2] {
        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width*scale, pixelsHigh: height*scale,
                                     bitsPerSample: 8, samplesPerPixel: layer == "Front" ? 4 : 3,
                                     hasAlpha: layer == "Front", isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)!
        let w = CGFloat(width*scale), h = CGFloat(height*scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
        if layer != "Front" {
            let start = NSColor(srgbRed: 0.04, green: 0.05, blue: 0.1, alpha: 1)
            let end = NSColor(srgbRed: 0.41, green: 0.09, blue: 0.06, alpha: 1)
            NSGradient(starting: start, ending: end)!.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 24)
        }
        if layer != "Back" {
            let size = min(w * 0.16, h * 0.45)
            let word = NSMutableAttributedString(string: "ManiFlix", attributes: [.font: NSFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: NSColor.white])
            word.addAttribute(.foregroundColor, value: NSColor.systemOrange, range: NSRange(location: 4, length: 4))
            word.draw(at: NSPoint(x: (w-word.size().width)/2, y: (h-word.size().height)/2))
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "mark-\(scale).png"
        images.append(["idiom":"tv","filename":name,"scale":"\(scale)x"])
        try contents(directory, ["images":images])
        try pixels.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: directory + "/" + name))
    }
}
try contents(root, [:])
var assets = [[String:String]]()
for (w,h,role) in [(400,240,"primary-app-icon"),(1280,768,"primary-app-icon"),(1920,720,"top-shelf-image"),(2320,720,"top-shelf-image-wide")] {
    let icon = role == "primary-app-icon"
    let file = "\(w)." + (icon ? "imagestack" : "imageset")
    let folder = "\(group)/\(file)"
    assets.append(["idiom":"tv","role":role,"size":"\(w)x\(h)","filename":file])
    if icon {
        let layers = ["Front","Back"]
        try contents(folder, ["layers":layers.map { ["filename":$0 + ".imagestacklayer"] }])
        for layer in layers {
            let path = folder + "/" + layer + ".imagestacklayer"
            try contents(path, [:])
            try render(path + "/Content.imageset", width:w, height:h, layer:layer)
        }
    } else {
        try render(folder, width:w, height:h, layer:"Shelf")
    }
}
try contents(group, ["assets":assets])
