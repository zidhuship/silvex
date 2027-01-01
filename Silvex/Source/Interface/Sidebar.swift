// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct Sidebar: View {
    static let width:CGFloat = 222
    @ObservedObject var store:Store
    private func open(_ page:Page) {
        store.page = page
        if page == .shaders { store.scanCache() }
    }
    private func badge(_ page:Page) -> Bool {
        page == .setup && (store.needsEngine || store.outdated || store.engineUpdate != nil || store.requirement != nil)
    }
    private var pages:some View {
        VStack(spacing:2) {
            ForEach(Page.allCases,id:\.self) { page in
                let on = store.page == page
                Button { open(page) } label: {
                    HStack(spacing:11) {
                        Image(systemName:page.icon).font(.system(size:14,weight:.semibold)).foregroundStyle(on ? .white : Color.soft).frame(width:20)
                        Text(tr:page.rawValue).font(.system(size:14,weight:on ? .semibold:.medium)).foregroundStyle(on ? .white : Color.paper.opacity(0.78))
                        Spacer()
                        if badge(page) { Circle().fill(Color.signal).frame(width:8,height:8).accessibilityLabel(tr("Needs attention")) }
                    }.padding(.horizontal,12).frame(height:33)
                        .background { if on { GlassFill(shape:RoundedRectangle(cornerRadius:11,style:.continuous)) } }.contentShape(Capsule())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected:[])
            }
        }
    }
    private var games:some View {
        let winGames = store.allWindowsGames
        return VStack(alignment:.leading,spacing:2) {
            Text(tr:"Games").font(.system(size:12,weight:.semibold)).foregroundStyle(Color.soft).padding(.leading,12).padding(.bottom,4)
            ForEach(store.library.games.prefix(5)) { game in
                let on = store.page != .bottles && game.id == store.game?.id
                Button { store.select(game); open(.play) } label: {
                    HStack(spacing:11) {
                        GameTile(title:game.shownTitle,on:on)
                        Text(verbatim:game.shownTitle).font(.system(size:13,weight:.medium)).lineLimit(1)
                        Spacer()
                    }.padding(.horizontal,12).frame(height:32).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(store.locked).accessibilityAddTraits(on ? .isSelected:[])
            }
            ForEach(winGames.prefix(5), id:\.program.id) { entry in
                let on = store.page == .bottles && entry.bottle.id == store.bottles.selectedBottle?.id
                Button { store.openWindowsGame(entry.program, in:entry.bottle) } label: {
                    HStack(spacing:11) {
                        GameTile(title:entry.program.name,on:on)
                        Text(verbatim:entry.program.name).font(.system(size:13,weight:.medium)).lineLimit(1)
                        Spacer()
                    }.padding(.horizontal,12).frame(height:32).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(store.locked).accessibilityAddTraits(on ? .isSelected:[])
            }
            Menu {
                Button(tr("Console Game")) { store.addConsoleGame() }
                Button(tr("Windows Game")) { store.addWindowsGame() }
            } label: {
                HStack(spacing:11) {
                    Image(systemName:"plus").font(.system(size:12,weight:.bold)).foregroundStyle(Color.soft).frame(width:20)
                    Text(tr:"Add a Game…").font(.system(size:13)).foregroundStyle(Color.soft)
                    Spacer()
                }.padding(.horizontal,12).frame(height:30).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).disabled(store.locked)
        }
    }
    private func meter(_ name:String,_ value:String,_ part:Double,warn:Bool = false) -> some View {
        VStack(spacing:5) {
            HStack {
                Text(tr:name).foregroundStyle(Color.soft)
                Spacer()
                Text(tr:value).fontWeight(.medium).monospacedDigit()
            }.font(.system(size:11))
            GeometryReader { box in
                Capsule().fill(Color.paper.opacity(0.12))
                Capsule().fill(warn ? Color.orange:Color.signal).frame(width:max(4,box.size.width*min(1,max(0,part))))
            }.frame(height:4)
        }.accessibilityElement(children:.ignore).accessibilityLabel(tr(name)).accessibilityValue(tr(value))
    }
    private var mac:some View {
        let (word,part):(String,Double) = switch store.heat {
        case .nominal: ("Cool",0.2)
        case .fair: ("Warm",0.5)
        case .serious: ("Hot",0.8)
        case .critical: ("Too hot",1)
        @unknown default: ("–",0)
        }
        return VStack(spacing:11) {
            meter("Graphics",store.gpu.map { "\($0)%" } ?? "–",Double(store.gpu ?? 0)/100)
            meter("Memory",store.ram.map { String(format:"%.1f of %d GB",$0,Hardware.memory) } ?? "–",(store.ram ?? 0)/Double(max(1,Hardware.memory)))
            meter("Heat",word,part,warn:store.heat == .serious || store.heat == .critical)
        }.padding(12).background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
    private var search:some View {
        Button { store.searching = true } label: {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").font(.system(size:12,weight:.semibold))
                Text(tr:"Search").font(.system(size:13))
                Spacer()
                Text(verbatim:"⌘K").font(.system(size:11,weight:.medium))
            }.foregroundStyle(Color.soft).padding(.horizontal,11).frame(height:32).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:9,style:.continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr("Search settings and actions"))
    }
    private func column(meters:Bool) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                SilvexMark().frame(width:26,height:26)
                Text(tr:"Silvex").font(.system(size:17,weight:.bold))
            }.padding(.leading,12).padding(.top,48).padding(.bottom,14)
            search.padding(.bottom,12)
            pages
            games.padding(.top,18)
            Spacer(minLength:10)
            if meters { mac }
            Button { Links.open(Links.help) } label: { HStack(spacing:7) { TelegramMark(); Text(tr:"Get help") } }
                .buttonStyle(GlassStyle(wide:true)).help(tr("Ask in the Silvex group on Telegram")).padding(.top,12)
            Button { Links.open(Links.coffee) } label: { Label(tr("Buy me a coffee"),systemImage:"cup.and.saucer.fill") }
                .buttonStyle(GlassStyle(wide:true)).help(tr("buymeacoffee.com/zidhuxd")).padding(.top,8).padding(.bottom,12)
        }
    }
    var body:some View {
        // In a low window with many games, the meters make room.
        // The reader keeps the column from setting the smallest height of the window.
        GeometryReader { place in
            ViewThatFits(in:.vertical) { column(meters:true); column(meters:false); ScrollView { column(meters:false) } }.frame(width:place.size.width,height:place.size.height)
        }.padding(.horizontal,10).frame(width:Self.width).frame(maxHeight:.infinity).liquidGlass(24)
    }
}

/// A game without a picture: its first letter.
private struct GameTile: View {
    let title:String
    let on:Bool
    var body:some View {
        RoundedRectangle(cornerRadius:6,style:.continuous).fill(on ? Color.paper:Color.paper.opacity(0.16))
            .overlay(Text(verbatim:String(title.first ?? "S").uppercased()).font(.system(size:11,weight:.bold)).foregroundStyle(on ? Color.black:Color.paper))
            .frame(width:20,height:20).accessibilityHidden(true)
    }
}
