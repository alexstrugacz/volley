import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255)/255, green: Double((hex >> 8) & 255)/255, blue: Double(hex & 255)/255)
    }
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(Color(hex: appearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua ? dark : light))
        })
    }
    static let ink = dynamic(0x202333,0xF1F1FA)
    static let muted = dynamic(0x70758B,0xADB0C4)
    static let paper = dynamic(0xFFFFFF,0x1B1C23)
    static let side = dynamic(0xF6F7FB,0x171820)
    static let line = dynamic(0xE8EAF1,0x30313B)
    static let violet = dynamic(0x554ADC,0xA8A1FF)
    static let wash = dynamic(0xEAE9FF,0x333052)
    static let amber = dynamic(0xAF6119,0xF9B567)
    static let mint = dynamic(0x097E73,0x52CABA)
    static let accounts = [0x7062EC,0xEE7166,0x369DDD,0x17AF90,0xEBAB42].map { Color(hex: UInt32($0)) }
}
extension Account {
    var tint: Color { Color.accounts[color % Color.accounts.count] }
}
struct Logo: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            context.scaleBy(x: w/32, y: w/32)
            let box = Path(roundedRect: CGRect(x:0,y:0,width:32,height:32), cornerRadius: 9)
            context.fill(box, with: .linearGradient(Gradient(colors:[Color(hex: 0x8673FF),Color(hex: 0x493DDD)]), startPoint: .zero,endPoint: CGPoint(x:28,y:32)))
            var p = Path()
            p.move(to: CGPoint(x:5.3,y:9))
            p.addLine(to: CGPoint(x:11.5,y:9))
            p.addLine(to: CGPoint(x:15,y:16.8))
            p.addLine(to: CGPoint(x:22,y:7.5))
            p.addLine(to: CGPoint(x:28,y:7.5))
            p.addLine(to: CGPoint(x:15.8,y:24))
            p.addLine(to: CGPoint(x:12.7,y:24))
            p.closeSubpath()
            context.fill(p, with: .color(.white))
        }.aspectRatio(1,contentMode: .fit)
    }
}

struct Filled: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal,16).frame(height:36)
            .background(LinearGradient(colors: [Color(hex:0x7061EE),Color(hex:0x594BDC)], startPoint:.top,endPoint:.bottom),in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: Color(hex:0x5246D8).opacity(0.18),radius:4,y:2)
            .opacity(configuration.isPressed ? 0.76 : 1)
    }
}
struct Soft: ButtonStyle {
    var tint: Color = .violet
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:12,weight:.medium)).foregroundStyle(tint)
            .padding(.horizontal,11).frame(height:29)
            .background(tint.opacity(configuration.isPressed ? 0.18 : 0.09),in: RoundedRectangle(cornerRadius:8))
    }
}
struct Avatar: View {
    let name: String
    var size: CGFloat = 38
    var body: some View {
        let colors: [Color] = [.violet, .mint, .amber, .dynamic(0xB04A7A,0xFF92BE),.dynamic(0x2C75BB,0x83BEFF), .dynamic(0x8D55BB,0xD397FF)]
        let hue = colors[name.utf8.map(Int.init).reduce(0,+) % colors.count]
        let initials = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        Text(initials.isEmpty ? "?" : initials).font(.system(size:size*0.34,weight:.semibold,design:.rounded)).foregroundStyle(hue)
            .frame(width:size,height:size).background(hue.opacity(0.13), in: Circle())
    }
}
struct Tag: View {
    let text: String
    let icon: String
    var color: Color = .muted
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size:10,weight:.medium))
            Text(text).font(.system(size:11.5,weight:.medium))
        }.foregroundStyle(color).padding(.horizontal,9).padding(.vertical,5).background(color.opacity(0.09), in: Capsule())
    }
}

struct Horizon: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let night = scheme == .dark
        Canvas { ctx, size in
            let h = size.height, w = size.width
            let tw = min(470, w*0.56)
            ctx.translateBy(x: w-tw, y:0)
            ctx.scaleBy(x:tw/460, y:h/150)
            func tint(_ l: UInt32,_ d: UInt32) -> Color { Color(hex:night ? d : l) }
            for i in [0,1,2] {
                let r = CGFloat(60-i*12)
                ctx.fill(Path(ellipseIn:CGRect(x:318-r,y:60-r,width:2*r,height:2*r)),with:.color(tint(0xFFDFC9,0xBCACFF).opacity(0.2)))
            }
            ctx.fill(Path(ellipseIn:CGRect(x:291,y:33,width:54,height:54)),with:.linearGradient(Gradient(colors:[tint(0xFFAC76,0xD8D4FF),tint(0xFFDBA9,0xA697F8)]),startPoint:CGPoint(x:0,y:32),endPoint:CGPoint(x:0,y:87)))
            func ridge(_ points: [(CGFloat,CGFloat)], _ a: Color, _ b: Color) {
                var p = Path()
                p.move(to: CGPoint(x:0,y:151))
                for (x,y) in points { p.addLine(to: CGPoint(x:x,y:y)) }
                p.addLine(to: CGPoint(x:461,y:151)); p.closeSubpath()
                ctx.fill(p, with: .linearGradient(Gradient(colors:[a,b]),startPoint:CGPoint(x:251,y:55),endPoint:CGPoint(x:251,y:155)))
            }
            ridge([(0,146),(68,104),(101,114),(179,61),(191,65),(207,54),(228,73),(241,77),(276,106),(325,71),(354,93),(415,49),(462,72)],tint(0xC1C2FB,0x484974),tint(0xE2D9FF,0x2F3250))
            ridge([(0,149),(97,128),(165,88),(187,99),(225,86),(272,112),(286,107),(323,121),(374,83),(400,97),(441,64),(461,69)],tint(0xA5A8F0,0x656799),tint(0xCAC9FF,0x434670))
            ridge([(0,150),(86,129),(124,133),(184,107),(224,117),(266,133),(311,124),(351,106),(374,108),(405,94),(461,83)],tint(0x9695E8,0x7371AD),tint(0xAFACFB,0x5C599C))
            ridge([(0,150),(136,148),(203,132),(237,136),(299,145),(374,127),(428,116),(461,96)],tint(0x797BD9,0x817BCD),tint(0x817DE2,0x6A64AD))
            for i in 0...34 {
                let x = CGFloat(i*5+295), base = 151-pow((x-295)/165,2)*49
                let s = CGFloat((i*17)%13)+6+(x-295)/8
                var tree = Path()
                for tier in 0..<3 {
                    let y = base-s+CGFloat(tier)*s*0.25, r = s*(0.09+CGFloat(tier)*0.027)
                    tree.move(to: CGPoint(x:x,y:y))
                    tree.addLine(to: CGPoint(x:x-r,y:y+s/2))
                    tree.addLine(to: CGPoint(x:x+r,y:y+s/2))
                    tree.closeSubpath()
                }
                ctx.fill(tree, with: .color(tint(0x7B78D8,0x655FA5)))
            }
            for (x,y,r) in [(242.0,38.0,7.0),(263,29,5),(272,49,4)] {
                var bird = Path()
                bird.move(to:CGPoint(x:x-r,y:y))
                bird.addQuadCurve(to:CGPoint(x:x,y:y+r/2),control:CGPoint(x:x-1,y:y))
                bird.addQuadCurve(to:CGPoint(x:x+r,y:y),control:CGPoint(x:x+1,y:y))
                ctx.stroke(bird, with:.color(tint(0x7071B6,0xBEC3FF)),style:StrokeStyle(lineWidth:1.6,lineCap:.round))
            }
            let sky = tint(0xF1F1FF,0x28283D)
            ctx.fill(Path(CGRect(x:-1,y:0,width:230,height:150)),with:.linearGradient(Gradient(colors:[sky,sky.opacity(0)]),startPoint:CGPoint(x:45,y:0),endPoint:CGPoint(x:230,y:0)))
        }
        .background(LinearGradient(colors:[Color.dynamic(0xF1F1FF,0x28283D),Color.dynamic(0xF1F1FF,0x28283D),Color.dynamic(0xE6E5FF,0x37395D)],startPoint:.leading,endPoint:.trailing))
        .accessibilityHidden(true)
    }
}

func relative(_ date: Date, now: Date = Date()) -> String {
    let time = Int(now.timeIntervalSince(date))
    if time < 60 { return "Now" }
    if time < 3600 { return "\(time/60)m" }
    if Calendar.current.isDate(date, inSameDayAs: now) { return date.formatted(date:.omitted, time:.shortened) }
    if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
    return date.formatted(.dateTime.month(.abbreviated).day())
}
