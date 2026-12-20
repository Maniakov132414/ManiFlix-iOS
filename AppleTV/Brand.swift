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
func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
func mark(_ frame: NSRect) {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext.current!.cgContext
    context.translateBy(x: frame.minX, y: frame.minY)
    context.scaleBy(x: frame.width/120, y: frame.height/100)
    func glass(_ shape: NSBezierPath, _ shades: [Int]) {
        NSGradient(colors: shades.map { color($0) })!.draw(in: shape, angle: 70)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        let stroke = NSGradient(colors: [color(0xffffff, 0.22),color(0xffffff, 0.02),color(0xffffff, 0.85)])!
        let edge = shape.cgPath.copy(strokingWithWidth: 2.8, lineCap: .round, lineJoin: .round, miterLimit: 2)
        context.addPath(edge)
        context.clip()
        stroke.draw(in: shape.bounds, angle: 100)
        NSGraphicsContext.restoreGraphicsState()
    }
    for offset in [CGFloat(3), CGFloat(41)] {
        let bar = NSBezierPath(roundedRect: NSRect(x: offset, y: 3, width: 22, height: 94), xRadius: 11, yRadius: 11)
        bar.transform(using: AffineTransform(m11: 1, m12: 0, m21: 0.27, m22: 1, tX: 0, tY: 0))
        glass(bar, [0xc0cadc,0xf6f9ff,0xffffff])
    }
    let play = NSBezierPath()
    play.move(to: NSPoint(x: 81, y: 35))
    play.curve(to: NSPoint(x: 91, y: 30), controlPoint1: NSPoint(x:81,y:29),controlPoint2:NSPoint(x:86,y:27))
    play.line(to: NSPoint(x:114,y:46))
    play.curve(to: NSPoint(x:114,y:58),controlPoint1:NSPoint(x:120,y:50),controlPoint2:NSPoint(x:120,y:54))
    play.line(to: NSPoint(x:91,y:75))
    play.curve(to: NSPoint(x:81,y:70),controlPoint1:NSPoint(x:85,y:79),controlPoint2:NSPoint(x:81,y:76))
    play.close()
    glass(play,[0xe11838,0xff482c,0xff9967])
    glass(NSBezierPath(ovalIn: NSRect(x:82,y:4,width:17,height:17)),[0x667592,0xe2ebfe])
}
func render(_ directory: String, width: Int, height: Int, layer: String) throws {
    var images = [[String:String]]()
    for scale in [1,2] {
        let alpha = layer == "Front" || layer == "Mark"
        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width*scale, pixelsHigh: height*scale,
                                     bitsPerSample: 8, samplesPerPixel: alpha ? 4 : 3,
                                     hasAlpha: alpha, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)!
        let w = CGFloat(width*scale), h = CGFloat(height*scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
        let rect = NSRect(x: 0, y: 0, width: w, height: h)
        if !alpha {
            NSGradient(colors: [color(0x314058),color(0x0d1120),color(0x190d1b)])!.draw(in: rect, angle: -56)
            NSGradient(colors: [color(0xff452d,0.38),color(0xff4937,0)])!.draw(
                fromCenter:NSPoint(x:w*0.75,y:h*0.53),radius:0,
                toCenter:NSPoint(x:w*0.75,y:h*0.53),radius:h*0.69,options:[])
        } else {
            NSGraphicsContext.current!.cgContext.clear(rect)
        }
        if layer == "Mark" { mark(rect) }
        if layer == "Front" { mark(NSRect(x:w/2-h*0.36,y:h*0.20,width:h*0.72,height:h*0.60)) }
        if layer == "Shelf" {
            let word = NSAttributedString(string:"ManiFlix",attributes:[.font:NSFont.systemFont(ofSize:h*0.30,weight:.bold),.foregroundColor:NSColor.white])
            let x = (w - word.size().width - h*0.51)/2
            mark(NSRect(x:x,y:h*0.32,width:h*0.432,height:h*0.36))
            word.draw(at:NSPoint(x:x+h*0.51,y:(h-word.size().height)/2))
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "mark-\(scale).png"
        images.append(["idiom":"tv","filename":name,"scale":"\(scale)x"])
        try contents(directory, ["images":images])
        try pixels.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: directory + "/" + name))
    }
}
try contents(root, [:])
try render("\(root)/ManiMark.imageset", width:120,height:100,layer:"Mark")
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
