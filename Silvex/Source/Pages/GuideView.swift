// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// The strip of the Silvex mark. It has five strokes, one for every step of the first setup.
private struct FoldedS: Shape {
    static let points:[(CGFloat,CGFloat)] = [(75,28),(38,28),(27,43),(73,57),(62,72),(25,72)]
    func path(in box:CGRect) -> Path {
        // The strip alone, without the empty rim of the icon.
        let u = min(box.width/62,box.height/56)
        var path = Path()
        path.addLines(Self.points.map { CGPoint(x:box.midX+($0.0-50)*u,y:box.midY+($0.1-50)*u) })
        return path
    }
    /// How much of the strip is folded after `strokes`, where 4.5 is half of the last one.
    static func portion(_ strokes:Double) -> Double {
        let lengths = zip(points,points.dropFirst()).map { Double(hypot($1.0-$0.0,$1.1-$0.1)) }
        let whole = max(0,min(5,strokes)), full = Int(whole)
        let part = full < 5 ? lengths[full]*(whole-Double(full)) : 0
        return (lengths.prefix(full).reduce(0,+)+part)/lengths.reduce(0,+)
    }
}

/// A picture in a coloured tile, like the icons in System Settings.
struct Picture: View {
    let symbol:String
    let color:Color
    var size:CGFloat = 54
    var body:some View {
        RoundedRectangle(cornerRadius:size*0.25,style:.continuous).fill(color.gradient)
            .overlay(RoundedRectangle(cornerRadius:size*0.25,style:.continuous).strokeBorder(.white.opacity(0.22)))
            .overlay(Image(systemName:symbol).font(.system(size:size*0.46,weight:.semibold)).foregroundStyle(.white))
            .frame(width:size,height:size).accessibilityHidden(true)
    }
}

/// The chip of this Mac.
private struct ChipPicture: View {
    var body:some View {
        let shape = RoundedRectangle(cornerRadius:13,style:.continuous)
        shape.fill(Color(rgb:0x0B0B0D))
            .overlay(shape.strokeBorder(LinearGradient(colors:[Color(rgb:0xFF9A5A),Color(rgb:0xE2568C),Color(rgb:0x5670FF)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:2))
            .overlay(Text(verbatim:Hardware.chip.replacingOccurrences(of:"Apple ",with:"")).font(.system(size:20,weight:.bold)).minimumScaleFactor(0.4).lineLimit(1).foregroundStyle(.white).padding(7))
            .frame(width:54,height:54).accessibilityHidden(true)
    }
}

/// A folder with the two kinds of files to look for. The files rise under the pointer.
private struct FolderPicture: View {
    let added:Bool
    var open = false
    private func paper(_ name:String) -> some View {
        RoundedRectangle(cornerRadius:10,style:.continuous).fill(LinearGradient(colors:[.white,Color(rgb:0xDCE0EC)],startPoint:.top,endPoint:.bottom))
            .overlay(alignment:.top) {
                VStack(spacing:9) {
                    Text(verbatim:name).font(.system(size:21,weight:.bold,design:.rounded)).foregroundStyle(Color(rgb:0x2A3ED2))
                    ForEach([54.0,40.0],id:\.self) { Capsule().fill(Color(rgb:0xB9C0D6)).frame(width:$0,height:5) }
                }.padding(.top,14)
            }.frame(width:92,height:116).shadow(color:.black.opacity(0.28),radius:6,y:3)
    }
    var body:some View {
        let up:CGFloat = open ? 12:0
        ZStack(alignment:.bottom) {
            ZStack(alignment:.bottomLeading) {
                RoundedRectangle(cornerRadius:16,style:.continuous).frame(width:96,height:150)
                RoundedRectangle(cornerRadius:18,style:.continuous).frame(width:236,height:132)
            }.foregroundStyle(Color(rgb:0x2336B8))
            paper(".rpf").rotationEffect(.degrees(-8)).offset(x:-46,y:-50-up)
            paper(".exe").rotationEffect(.degrees(7)).offset(x:48,y:-54-up)
            let front = RoundedRectangle(cornerRadius:20,style:.continuous)
            front.fill(LinearGradient(colors:[Color(rgb:0x7C93FF),Color(rgb:0x3F5BF5)],startPoint:.top,endPoint:.bottom))
                .overlay(front.strokeBorder(LinearGradient(colors:[.white.opacity(0.6),.white.opacity(0.08)],startPoint:.top,endPoint:.bottom)))
                .overlay(Image(systemName:added ? "checkmark" : "plus").font(.system(size:44,weight:.bold)).foregroundStyle(.white.opacity(0.94)))
                .frame(width:250,height:112)
        }.frame(width:260,height:196,alignment:.bottom).environment(\.layoutDirection,.leftToRight)
            .accessibilityHidden(true)
    }
}

private struct FolderButton: View {
    let added:Bool
    let action:() -> Void
    @LocalState private var hover = false
    var body:some View {
        Button(action:action) { FolderPicture(added:added,open:hover).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { hover = $0 }
            .accessibilityLabel(tr("Choose Your Game"))
    }
}

private struct Fitting: ViewModifier {
    func body(content:Content) -> some View {
        ViewThatFits(in:.vertical) { content; ScrollView { content.padding(.trailing,16) } }
    }
}

/// The first setup, in the whole window: language, welcome, game, graphics, engine. Then the main screen.
struct GuideView: View {
    @ObservedObject var store: Store
    let step: Int
    static let last = 4
    private let clock = Timer.publish(every:4,on:.main,in:.common).autoconnect()
    private var ready:Bool { !store.needsEngine && !store.installing }

    // MARK: The mark, folded one stroke further with every step

    private var strokes:Double {
        if step < Self.last { return Double(step+1) }
        return ready ? 5 : 4 + (store.installing ? store.setupProgress.fraction ?? 0 : 0)
    }
    private func strip(_ width:CGFloat) -> some View {
        let line = StrokeStyle(lineWidth:width*0.18,lineJoin:.miter,miterLimit:3)
        return ZStack {
            FoldedS().stroke(Color.paper.opacity(0.10),style:line)
            FoldedS().trim(from:0,to:FoldedS.portion(strokes)).stroke(
                LinearGradient(stops:[.init(color:.white,location:0),.init(color:Color(rgb:0xC4C2BA),location:0.55),.init(color:Color(rgb:0x4A63F0),location:0.86)],
                               startPoint:UnitPoint(x:0.66,y:0.07),endPoint:UnitPoint(x:0.27,y:0.96)),style:line)
        }.frame(width:width,height:width*0.9)
            .environment(\.layoutDirection,.leftToRight)
            .accessibilityElement(children:.ignore).accessibilityLabel(tr("Step \(step+1) of \(Self.last+1)"))
    }

    // MARK: Parts

    private func page<Content:View>(_ title:String,_ lead:String,@ViewBuilder content:() -> Content) -> some View {
        VStack(spacing:0) {
            Text(tr:title).font(.system(size:38,weight:.semibold)).accessibilityAddTraits(.isHeader)
            Text(tr:lead).font(.system(size:16)).foregroundStyle(Color.soft).padding(.top,10).padding(.bottom,44)
            content()
        }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity)
    }
    private func line<Icon:View,Extra:View>(_ title:String,_ detail:String,@ViewBuilder icon:() -> Icon,@ViewBuilder extra:() -> Extra) -> some View {
        HStack(spacing:20) {
            icon()
            VStack(alignment:.leading,spacing:4) {
                Text(tr:title).font(.system(size:17,weight:.semibold))
                Text(tr:detail).font(.system(size:15)).foregroundStyle(Color.soft).fixedSize(horizontal:false,vertical:true)
            }.multilineTextAlignment(.leading).accessibilityElement(children:.combine)
            Spacer(minLength:0)
            extra()
        }.padding(.bottom,26)
    }
    private func line<Icon:View>(_ title:String,_ detail:String,@ViewBuilder icon:() -> Icon) -> some View {
        line(title,detail,icon:icon) { EmptyView() }
    }
    private func tile<Content:View>(_ on:Bool,height:CGFloat,_ choose:@escaping () -> Void,@ViewBuilder content:() -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:18,style:.continuous)
        let inside = content()
        return Button(action:choose) {
            inside.padding(14).frame(maxWidth:.infinity,minHeight:height)
                .background(shape.fill(Color.paper.opacity(on ? 0.11:0.055)))
                .overlay(shape.strokeBorder(on ? Color.signal : .clear,lineWidth:2.5))
                .overlay(alignment:.topTrailing) { if on { Image(systemName:"checkmark.circle.fill").font(.system(size:20)).foregroundStyle(.white,Color.signal).padding(11) } }
                .contentShape(shape)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private let three = Array(repeating:GridItem(.flexible(),spacing:14),count:3)

    // MARK: The five steps

    private var language:some View {
        page("Choose your language","You can change it later in Setup.") {
            LazyVGrid(columns:three,spacing:14) {
                ForEach(Language.allCases,id:\.self) { item in
                    tile(store.language == item,height:128,{ store.language = item }) {
                        VStack(spacing:9) {
                            Text(verbatim:item.greeting).font(.system(size:30,weight:.semibold))
                            Text(verbatim:item.name).font(.system(size:15)).foregroundStyle(Color.soft)
                        }
                    }.accessibilityLabel(item.name)
                }
            }.environment(\.layoutDirection,.leftToRight).frame(maxWidth:680)
        }
    }
    private var welcome:some View {
        page("Welcome to Silvex","Play your game on your Mac.") {
            VStack(spacing:0) {
                line("Made for this Mac","Silvex picks the best settings for you.") { ChipPicture() }
                line("Bring your own game","Silvex comes without games. Your files are never changed.") { Picture(symbol:"gamecontroller.fill",color:Color(rgb:0xF0752E)) }
                line("Set up in a few minutes","You only do this once.") { Picture(symbol:"clock.fill",color:Color(rgb:0x2FA866)) }
            }.frame(maxWidth:500)
        }
    }
    private var game:some View {
        page(store.game == nil ? "Add your game" : "Your game is added",store.game == nil ? "Choose the whole game folder. Silvex finds the rest." : "Silvex opens it from where it is.") {
            if let game = store.game {
                FolderButton(added:true) { store.changeGuideConsoleGame() }.padding(.bottom,24)
                Text(verbatim:game.shownTitle).font(.system(size:20,weight:.semibold)).lineLimit(1)
                Text(verbatim:game.path).font(.system(size:13)).foregroundStyle(Color.soft).lineLimit(1).truncationMode(.middle).frame(maxWidth:480).padding(.top,5).help(game.path)
                HStack(spacing:12) {
                    Button(tr("Console Game")) { store.changeGuideConsoleGame() }.glassButton()
                    Button(tr("Windows Game")) { store.addWindowsGame() }.glassButton()
                }.padding(.top,18)
            } else {
                HStack(spacing:16) {
                    tile(false,height:164,{ store.changeGuideConsoleGame() }) {
                        VStack(spacing:0) {
                            Picture(symbol:"gamecontroller.fill",color:Color(rgb:0x5670FF),size:50).padding(.bottom,14)
                            Text(tr:"Console Game").font(.system(size:18,weight:.semibold))
                            Text(tr:"Choose a console game folder or its main .exe.").font(.system(size:13)).foregroundStyle(Color.soft).lineLimit(2,reservesSpace:true).padding(.top,4)
                        }
                    }
                    tile(false,height:164,{ store.addWindowsGame() }) {
                        VStack(spacing:0) {
                            Picture(symbol:"shippingbox.fill",color:Color(rgb:0x2FA866),size:50).padding(.bottom,14)
                            Text(tr:"Windows Game").font(.system(size:18,weight:.semibold))
                            Text(tr:"Choose any 32-bit or 64-bit Windows .exe for Bottles.").font(.system(size:13)).foregroundStyle(Color.soft).lineLimit(2,reservesSpace:true).padding(.top,4)
                        }
                    }
                }.frame(maxWidth:560).padding(.bottom,20)
                Text(tr:"Nothing is copied or moved.").font(.system(size:15)).foregroundStyle(Color.soft)
            }
        }.disabled(store.locked)
    }
    /// The same choices as on the Play page: a MacBook Air M5 has Steady 40 in place of the set for Max and Ultra chips.
    private var plain:[(id:Int,text:String,symbol:String,color:UInt32)] {
        [(0,"Best for most people","sparkles",0x5670FF),(7,"Smoothest, stays cool","wind",0x1FA3A3),(8,"Sharper, runs warmer","photo.fill",0x8A5CF0),
        (6,"Quickest controls, up to 40 FPS","bolt.fill",0xF0752E),(10,"If the game closes by itself","memorychip.fill",0x2FA866),
         store.picks.contains(40) ? (40,"Aims at 40 frames a second on screen","diamond.fill",0xDB4C86) : (9,"Sharpest, for Max and Ultra chips","diamond.fill",0xDB4C86)]
    }
    private var graphics:some View {
        page("How should it look?","Not sure? Keep Automatic. You can change it at any time.") {
            LazyVGrid(columns:three,spacing:14) {
                ForEach(plain,id:\.id) { item in
                    tile(store.picked == item.id,height:158,{ store.pick(item.id) }) {
                        VStack(spacing:0) {
                            Picture(symbol:item.symbol,color:Color(rgb:item.color),size:46).padding(.bottom,13)
                            Text(tr:item.id == 0 ? "Automatic" : item.id == 40 ? "Steady 40" : Preset.find(item.id).name).font(.system(size:17,weight:.semibold))
                            Text(tr:item.text).font(.system(size:13)).foregroundStyle(Color.soft).lineLimit(2,reservesSpace:true).padding(.top,4)
                        }
                    }
                }
            }.frame(maxWidth:720)
        }.disabled(store.locked || store.game?.supportsTuning == false)
    }
    private var needs:some View {
        page("One last thing","Your Mac needs these to run the game.") {
            VStack(spacing:0) {
                ForEach(Installer.steps(packed:store.packed),id:\.self) { item in
                    let done = store.absent.map { !$0.contains(item) } ?? false
                    line(item.name,store.absent == nil ? "Checking…" : done ? "Ready" : item.help) {
                        Picture(symbol:item == .toolkit ? "opticaldiscdrive.fill" : item == .rosetta ? "arrow.triangle.2.circlepath" : "hammer.fill",color:Color(rgb:item == .toolkit ? 0x7A7F8C : 0x2FA866))
                    } extra: {
                        if done { Image(systemName:"checkmark.circle.fill").font(.system(size:24)).foregroundStyle(.white,Color.signal).accessibilityHidden(true) }
                        else if store.absent != nil {
                            Button(tr(item == .tools || item == .rosetta ? "Install" : "Open Page")) { store.openRequirement(item) }.glassButton(blue:true)
                            if item == .toolkit { Button(tr("Choose .dmg")) { store.chooseToolkit() }.glassButton() }
                        }
                    }
                }
                line("Engine",store.packed ? "It is already inside Silvex. Takes about a minute and 2 GB." : "Downloads the source and builds it here. Takes about an hour and 15 GB.") { SilvexMark().frame(width:54,height:54) }
            }.frame(maxWidth:660)
        }.disabled(store.locked)
    }
    private var working:some View {
        let s = store.setupProgress
        return page("Installing the engine","You can keep using your Mac. Your game files stay where they are.") {
            strip(210).padding(.vertical,22)
            Text(tr:s.percent ?? "").font(.system(size:34,weight:.semibold)).monospacedDigit().padding(.top,18)
            Text(tr:s.title).font(.system(size:15)).foregroundStyle(Color.soft).padding(.top,6)
            Text(tr:s.advice).font(.system(size:15)).foregroundStyle(Color.soft).padding(.top,4)
        }
    }
    private var finished:some View {
        page("Ready to play",store.game == nil ? "Add a game on the main screen to start." : "Good to know:") {
            VStack(spacing:0) {
                line("The first start is slow, once",store.library.loadsEveryShader != false ? "It takes about 20 minutes. After that it is much faster." : "The first start builds them. It is slow once.") { Picture(symbol:"hourglass",color:Color(rgb:0xF0752E)) }
                line("Your saves are kept","Updates never touch them.") { Picture(symbol:"externaldrive.fill",color:Color(rgb:0x2FA866)) }
                line("Close other large apps","A browser alone can use the memory your game needs.") { Picture(symbol:"xmark",color:Color(rgb:0xDB4C86)) }
                line("Stuck?","Ask in the Silvex group on Telegram.") { TelegramMark(size:54) } extra: { Button(tr("Get Help")) { Links.open(Links.help) }.glassButton() }
            }.frame(maxWidth:560)
        }
    }

    // MARK: Moving on

    private func quiet(_ title:String,_ action:@escaping () -> Void) -> some View {
        Button(action:action) { Text(tr:title).padding(.vertical,12).contentShape(Rectangle()) }
            .buttonStyle(.plain).font(.system(size:15,weight:.medium)).foregroundStyle(Color.soft)
    }
    @ViewBuilder private var main:some View {
        if step == 2 && store.game == nil {
            HStack(spacing:12) {
                Button(tr("Console Game")) { store.changeGuideConsoleGame() }.buttonStyle(GlassStyle(blue:true,size:.large)).keyboardShortcut(.defaultAction).disabled(store.locked)
                Button(tr("Windows Game")) { store.addWindowsGame() }.buttonStyle(GlassStyle(size:.large)).disabled(store.locked)
            }
        } else if step < Self.last {
            Button(tr("Continue")) { store.showGuide(step+1) }.buttonStyle(GlassStyle(blue:true,size:.large)).keyboardShortcut(.defaultAction)
                .disabled(store.locked)
        } else if store.installing {
            Color.clear.frame(height:56)
        } else if ready {
            Button(tr(store.game == nil ? "Open Silvex" : "Play")) { store.closeGuide(play:store.game != nil) }.buttonStyle(GlassStyle(blue:true,size:.large)).keyboardShortcut(.defaultAction)
        } else {
            // The page above says what this does and how long it takes, so it is not asked twice.
            Button(tr("Install Engine")) { store.install(play:false,asked:store.packed) }.buttonStyle(GlassStyle(blue:true,size:.large)).keyboardShortcut(.defaultAction)
                .disabled(store.locked || store.engineStepsLeft)
        }
    }
    private var footer:some View {
        main.frame(maxWidth:.infinity).overlay {
            HStack {
                if step > 0 { quiet("Back") { store.showGuide(step-1) }.disabled(store.locked) }
                Spacer()
                if step == Self.last && ready { if store.game != nil { quiet("Open Silvex") { store.closeGuide() } } }
                else if step > 0 { quiet(step < Self.last ? "Skip Setup" : store.installing ? "Hide This" : "Finish Later") { store.closeGuide() } }
            }
        }
    }
    var body: some View {
        VStack(spacing:0) {
            // While the engine installs, the large mark below shows the progress.
            strip(58).opacity(store.installing ? 0:1).padding(.top,64).padding(.bottom,28)
            Group {
                switch step {
                case 0: language
                case 1: welcome
                case 2: game
                case 3: graphics
                default: if store.installing { working } else if ready { finished } else { needs }
                }
            }.modifier(Fitting()).id(step).frame(maxHeight:.infinity,alignment:.top)
            footer.padding(.top,14)
        }.padding(.horizontal,64).padding(.bottom,36).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.ground)
            .onAppear { store.checkSteps() }.onReceive(clock) { _ in store.checkSteps() }
    }
}
