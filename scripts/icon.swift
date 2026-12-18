import AppKit
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = size*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
                                   samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                   bytesPerRow:0,bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
        let rect = NSBezierPath(roundedRect:NSRect(x:96,y:96,width:832,height:832),xRadius:194,yRadius:194)
        let grad = NSGradient(starting:NSColor(srgbRed:0.49,green:0.44,blue:1,alpha:1),ending:NSColor(srgbRed:0.26,green:0.21,blue:0.83,alpha:1))!
        grad.draw(in:rect,angle:-68)
        let path = NSBezierPath()
        path.move(to:NSPoint(x:232,y:674))
        for (x,y) in [(396,674),(489,477),(666,717),(816,717),(501,296),(412,296)] { path.line(to:NSPoint(x:x,y:y)) }
        path.close()
        NSColor.white.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
