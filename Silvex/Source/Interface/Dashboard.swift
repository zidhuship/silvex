// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import Combine

struct Dashboard: View {
    static let size = CGSize(width:1200,height:780)
    static let smallest = CGSize(width:1060,height:720)
    static let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
    static let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""
    @ObservedObject var store: Store
    private let clock = Timer.publish(every:2,on:.main,in:.common).autoconnect()
    private var main: some View {
        ZStack(alignment:.leading) {
            // Behind the sidebar as well, so its glass has something to bend.
            if store.page == .play { Backdrop(store:store) }
            Group {
                switch store.page {
                case .play: HomePage(store:store)
                case .bottles: BottlesPage(store:store,model:store.bottles)
                case .activity: ActivityPage(store:store)
                case .graphics: GraphicsPanel(store:store)
                case .controls: ControlsPage(store:store)
                case .mods: ModsPage(store:store)
                case .saves: SavesPage(store:store)
                case .shaders: ShaderDashboard(store:store)
                case .setup:
                    if store.installing { SetupLiveView(store:store) } else { SetupPage(store:store) }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(.leading,Sidebar.width+10)
            Sidebar(store:store).padding(10)
            if store.searching { SearchPanel(store:store) }
        }
    }
    var body: some View {
        Group { if let step = store.guide { GuideView(store:store,step:step) } else { main } }
        .id(store.language)
        .environment(\.layoutDirection,store.language.rightToLeft ? .rightToLeft : .leftToRight)
        .ignoresSafeArea()
        .frame(minWidth:Self.smallest.width,maxWidth:.infinity,minHeight:Self.smallest.height,maxHeight:.infinity)
        .foregroundStyle(Color.paper)
        .background(Color.ground.ignoresSafeArea())
        .environment(\.colorScheme,.dark)
        .tint(Color.signal)
        .onAppear { store.loadScene() }
        .onReceive(clock) { _ in store.refresh() }
        .sheet(isPresented:Binding(get:{!store.openApps.isEmpty},set:{ if !$0 { store.closeApps(.cancel) } })) { OpenAppsPanel(store:store).interactiveDismissDisabled(store.quitting) }
        .sheet(isPresented:Binding(get:{!store.earlier.isEmpty},set:{ if !$0, !store.earlier.isEmpty { store.keepEarlier() } })) { EarlierPanel(store:store).interactiveDismissDisabled() }
        .sheet(isPresented:$store.spaceOpen) { SpacePanel(store:store).interactiveDismissDisabled(store.clearing) }
        .alert("Silvex",isPresented:Binding(get:{store.problem != nil},set:{if !$0 { store.problem=nil }})) {
            if let log = store.problemLog { Button(tr("Copy Details")) { store.copy(log) } }
            Button(tr("OK"),role:.cancel) {}
        } message: { Text(tr:store.problem ?? "") }
    }
}

/// The player's own last session. Until there is one, the Silvex mark in the free space beside the title.
struct Backdrop: View {
    @ObservedObject var store:Store
    var body:some View {
        GeometryReader { box in
            if let scene = store.scene {
                Image(nsImage:scene).resizable().interpolation(.high).aspectRatio(contentMode:.fill)
                    .frame(width:box.size.width,height:box.size.height).clipped()
                    .overlay(LinearGradient(stops:[.init(color:.black.opacity(0.18),location:0),.init(color:.black.opacity(0.10),location:0.35),.init(color:Color.ground.opacity(0.92),location:0.84),.init(color:Color.ground,location:1)],startPoint:.top,endPoint:.bottom))
            } else {
                let side = min(box.size.height*0.36,box.size.width*0.24)
                SilvexStrip().frame(width:side*66/56,height:side)
                    .position(x:box.size.width-side*0.59-70,y:box.size.height*0.28)
                    .frame(width:box.size.width,height:box.size.height).clipped()
            }
        }.ignoresSafeArea().accessibilityHidden(true)
    }
}
