import AppKit
// Draw the local edition's icon at each scale from native vector paths.
func color(_ rgb:Int, alpha:CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat((rgb >> 16) & 255)/255,
            green:CGFloat((rgb >> 8) & 255)/255,
            blue:CGFloat(rgb & 255)/255,alpha:alpha)
}
func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
}
func fill(_ p:NSBezierPath,_ c:NSColor) { c.setFill(); p.fill() }
func gradient(_ p:NSBezierPath,_ top:Int,_ bottom:Int) {
    NSGradient(starting:color(bottom), ending:color(top))!.draw(in:p,angle:90)
}
func shadow(_ alpha:CGFloat, _ radius:CGFloat,_ dy:CGFloat, body:()->Void) {
    NSGraphicsContext.saveGraphicsState()
    let s=NSShadow()
    s.shadowColor=color(0x08353D,alpha:alpha)
    s.shadowOffset=NSSize(width:0,height:dy)
    s.shadowBlurRadius=radius
    s.set()
    body()
    NSGraphicsContext.restoreGraphicsState()
}
func draw(_ pixels:Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let g=NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.current=g
    let scale = CGFloat(pixels)/1024
    g.cgContext.scaleBy(x:scale,y:scale)
    let back=box(100,100,824,824,188)
    shadow(0.25,17*scale,-11*scale) {fill(back,color(0x096771))}
    gradient(back,0x29C9B1,0x007477)
    color(0xFFFFFF,alpha:0.35).setStroke();back.lineWidth=4;back.stroke()
    let page=box(222,231,580,547,78)
    shadow(0.30,34*scale,-16*scale) {fill(page,color(0xE1EEE6))}
    gradient(page,0xFFFEF6,0xFFF7DC)
    fill(box(222,638,580,13,1),color(0xDDDCCF))
    for x:CGFloat in [330,630] {
        fill(box(x,696,64,127,32),color(0x064D54))
        gradient(box(x+6,703,52,113,26),0x236466,0x0D3F47)
    }
    for (y,w):(CGFloat,CGFloat) in [(524,389),(424,226),(324,144)] {
        fill(box(300,y,w,42,21),color(0x105D61))
    }
    let badge=box(547,162,315,315,157.5)
    shadow(0.28,17*scale,-10*scale) {fill(badge,color(0xAB4B20))}
    gradient(badge,0xFF9C53,0xE75332)
    let mark=NSBezierPath()
    mark.move(to: NSPoint(x:627,y:309));mark.line(to:NSPoint(x:685,y:251))
    mark.line(to: NSPoint(x:791,y:379))
    mark.lineWidth=43;mark.lineJoinStyle = .round;mark.lineCapStyle = .round
    NSColor.white.setStroke();mark.stroke()
    g.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png,properties:[:])!
}
let out=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let suffix = scale == 1 ? "" : "@2x"
        let dest=out.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try draw(size*scale).write(to:dest)
    }
}
