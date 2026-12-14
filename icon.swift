import AppKit
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n=size*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(n)/100,y:CGFloat(n)/100)
        let tile=NSBezierPath(roundedRect:NSRect(x:6,y:6,width:88,height:88),xRadius:21,yRadius:21)
        NSGradient(starting:NSColor(red:0.04,green:0.22,blue:0.23,alpha:1),ending:NSColor(red:0.02,green:0.05,blue:0.08,alpha:1))!.draw(in:tile,angle:-65)
        let mint=NSColor(red:0.33,green:1,blue:0.76,alpha:1)
        mint.setStroke()
        ctx.setShadow(offset:.zero,blur:CGFloat(n)/15,color:mint.cgColor)
        let path=NSBezierPath()
        path.move(to:NSPoint(x:16,y:49))
        for (x,y) in [(31,49),(40,72),(53,27),(64,59),(70,49),(84,49)] {path.line(to:NSPoint(x:x,y:y))}
        path.lineJoinStyle = .round;path.lineCapStyle = .round;path.lineWidth=6;path.stroke()
        let file=".build/Pulse.iconset/icon_\(size)x\(size)"+(scale==2 ? "@2x":"")+".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:file))
    }
}
func block(_ name:String,_ content:Data)->Data {
    var size=UInt32(content.count+8).bigEndian
    return Data(name.utf8)+withUnsafeBytes(of:&size){Data($0)}+content
}
var icons=Data()
for (tag,n) in [("icp4",16),("icp5",32),("ic07",128),("ic08",256),("ic09",512),("ic10",1024)] {
    let filename=n==1024 ? "512x512@2x":"\(n)x\(n)"
    icons+=block(tag,try Data(contentsOf:URL(fileURLWithPath:".build/Pulse.iconset/icon_\(filename).png")))
}
try block("icns",icons).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
