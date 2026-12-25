// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Files of an earlier install were found: keep them, or start fresh.
struct EarlierPanel: View {
    @ObservedObject var store: Store
    private func row(_ item:Earlier) -> (symbol:String,color:UInt32,title:String,detail:String) {
        switch item {
        case .settings: return ("gamecontroller.fill",0xF0752E,"Your games and settings",store.library.games.isEmpty ? "No game added yet." : "Ready to use again.")
        case .saves: return ("externaldrive.fill",0x2FA866,"Your saves","Always kept, whatever you choose.")
        case .shaders: return ("sparkles",0x8A5CF0,"Finished shaders","Keep them and the game starts faster.")
        case .engine: return ("cpu.fill",0x5670FF,"Engine",Installer.ready ? "Already installed." : "From an earlier version. Silvex brings a newer one.")
        }
    }
    var body: some View {
        VStack(spacing:0) {
            SilvexMark().frame(width:64,height:64).padding(.bottom,16)
            Text(tr:"Welcome back").font(.system(size:28,weight:.semibold)).accessibilityAddTraits(.isHeader)
            Text(tr:"Silvex was on this Mac before. These files are still here:").font(.system(size:15)).foregroundStyle(Color.soft).padding(.top,8).padding(.bottom,26)
            VStack(spacing:16) {
                ForEach(store.earlier) { item in
                    let text = row(item)
                    HStack(spacing:16) {
                        Picture(symbol:text.symbol,color:Color(rgb:text.color),size:42)
                        VStack(alignment:.leading,spacing:3) {
                            Text(tr:text.title).font(.system(size:15,weight:.semibold))
                            Text(tr:text.detail).font(.system(size:13)).foregroundStyle(Color.soft).fixedSize(horizontal:false,vertical:true)
                        }.multilineTextAlignment(.leading)
                        Spacer(minLength:0)
                    }.accessibilityElement(children:.combine)
                }
            }.frame(maxWidth:380)
            Button(tr("Keep Everything")) { store.keepEarlier() }.buttonStyle(GlassStyle(blue:true,size:.large)).keyboardShortcut(.defaultAction).padding(.top,30)
            Button { store.startFresh() } label: { Text(tr:"Start Fresh").padding(.vertical,8).contentShape(Rectangle()) }
                .buttonStyle(.plain).font(.system(size:15,weight:.medium)).foregroundStyle(Color.soft).padding(.top,10)
            Text(tr:"Start Fresh moves your settings and shaders to the Trash. Your saves and the engine stay.").font(.system(size:12)).foregroundStyle(Color.soft).frame(maxWidth:380).padding(.top,4)
        }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).padding(32).frame(width:500)
            .background(Color.ground).foregroundStyle(Color.paper).environment(\.colorScheme,.dark).tint(Color.signal)
            .environment(\.layoutDirection,store.language.rightToLeft ? .rightToLeft : .leftToRight)
    }
}
