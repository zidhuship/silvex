// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Carbon
import Foundation

@main struct Checks {
    static func reject(_ work: () throws -> Void) {
        do { try work(); fatalError("Invalid input was accepted") } catch { }
    }
    @MainActor static func main() throws {
        // The same Mac everywhere, a MacBook Air M5, wherever the tests run.
        Hardware.fanless = true; FrameMethod.own = true; Graphics.easy = true; Graphics.rays = true; Graphics.airM5 = true
        let fm = FileManager.default
        let base = URL(fileURLWithPath:CommandLine.arguments[1]).resolvingSymlinksInPath()
        try installTests(base)
        try shareTests()
        try spaceTests(base)
        try uninstallTests(base)
        try logTests(base)
        try progressTests(base)
        try performanceTests(base)
        try restoreTests(base)
        try largeOutputTests()
        longSessionTests()
        try rayTests()
        try shortCodeTests()
        try airTests()
        try sweepTests(base)
        try suspendTests(base)
        steadyTests()
        try counterTests()
        try newsTests(base)
        try saveFileTests(base)
        try modTests(base)
        try updateTests(base)
        try pcProgramTests(base)
        let files = base.appendingPathComponent("Two Words")
        let backend = base.appendingPathComponent("engine")
        var managedLibrary = Library()
        managedLibrary.engine = Installer.root.path
        precondition(managedLibrary.waitsForQueue)
        managedLibrary.waitForShaders = false
        precondition(!managedLibrary.waitsForQueue)
        let cacheFixture = base.appendingPathComponent("Managed cache test")
        let bridge = cacheFixture.appendingPathComponent("target/metal/x86_64-unix/\(EngineName.file)_metal.so")
        try fm.createDirectory(at:bridge.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data().write(to:cacheFixture.appendingPathComponent(".silvex-studio"))
        precondition(!Installer.hasMetalUpdate(at:cacheFixture))
        try Data().write(to:cacheFixture.appendingPathComponent(".silvex-metal-ir"))
        precondition(!Installer.hasMetalUpdate(at:cacheFixture))
        try Data("cacheFixture".utf8).write(to:bridge)
        precondition(Installer.hasMetalUpdate(at:cacheFixture))
        print("PASS · managed Metal upgrade detection")
        let script = base.appendingPathComponent("outputs/Play Silvex.command")
        try fm.createDirectory(at:script.deletingLastPathComponent(),withIntermediateDirectories:true)
        let exe = files.appendingPathComponent("Test $(whoami) & copy.exe")
        let settings = base.appendingPathComponent("Library.json")
        let runner = backend.appendingPathComponent("tools/macos/repro-native.sh")
        try fm.createDirectory(at:files,withIntermediateDirectories:true)
        try fm.createDirectory(at:runner.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data().write(to:exe)
        reject { _ = try GameFile.choose(exe) }
        var header = Data(repeating:0,count:512)
        header[0]=77; header[1]=90; header[60]=128
        header[128]=80; header[129]=69; header[132]=100; header[133]=134
        header[150]=2; header[152]=11; header[153]=2
        try header.write(to:exe)
        reject { _ = try GameFile.choose(files) }
        header[211] = 8  // The in-memory image spans 128 MiB.
        try header.write(to:exe)
        let picked = try GameFile.choose(files)
        precondition(picked.url == exe)
        let alternateFile = files.appendingPathComponent("alternateFile.exe")
        var dll = header
        dll[151] = 32
        try dll.write(to:alternateFile)
        // A wrong program is never taken, but the one game beside it is found.
        reject { _ = try GameFile.inspect(alternateFile) }
        for pick in [files,alternateFile] { let found = try GameFile.choose(pick); precondition(found.url == exe) }
        dll[132] = 76; dll[151] = 0
        try dll.write(to:alternateFile)
        reject { _ = try GameFile.inspect(alternateFile) }
        let beside = try GameFile.choose(alternateFile)
        precondition(beside.url == exe)
        try fm.removeItem(at:alternateFile)
        // The launcher and the game in folders of their own.
        let pack = base.appendingPathComponent("Pack/One")
        for name in ["Launcher","Game","Game 2"] { try fm.createDirectory(at:pack.appendingPathComponent(name),withIntermediateDirectories:true) }
        let starter = pack.appendingPathComponent("Launcher/start.exe"), main = pack.appendingPathComponent("Game/main.exe")
        var small = header; small[211] = 0; small[210] = 0xE5
        try small.write(to:starter)
        reject { _ = try GameFile.choose(starter) }
        reject { _ = try GameFile.choose(pack) }
        try header.write(to:main)
        for pick in [starter,starter.deletingLastPathComponent(),pack,main] { let found = try GameFile.choose(pick); precondition(found.url == main) }
        // Two games: the player decides.
        try header.write(to:pack.appendingPathComponent("Game 2/main.exe"))
        reject { _ = try GameFile.choose(pack) }
        reject { _ = try GameFile.choose(starter) }
        let title = files.appendingPathComponent("Title.exe")
        let archive = files.appendingPathComponent("appdata0.rpf")
        try header.write(to:title)
        _ = try GameFile.inspect(title)
        let second = files.appendingPathComponent("other.rpf")
        try Data("9FPR".utf8).write(to:second)
        reject { _ = try GameFile.inspect(title) }
        try Data("test".utf8).write(to:archive)
        reject { _ = try GameFile.inspect(title) }
        try Data("9FPR".utf8).write(to:archive)
        _ = try GameFile.inspect(title)
        try fm.removeItem(at:title)
        try fm.removeItem(at:archive)
        try fm.removeItem(at:second)
        precondition(Preset.recommend(chip:"Apple M3 Pro",memory:36,modern:true) == 8)
        precondition(Preset.recommend(chip:"Apple M4",memory:16,modern:true) == 7)
        precondition(Preset.recommend(chip:"Apple M5",memory:16,modern:false) == 1)
        precondition(Preset.recommend(chip:"Apple M2",memory:16,modern:true) == 3)
        precondition(Preset.recommend(chip:"Apple M1",memory:8,modern:true) == 1)
        precondition(Installer.stage("SX_STEP Verifying the engine source") == "Verifying the engine source")
        let dmg = base.appendingPathComponent("Apple Toolkit.dmg")
        try Data().write(to:base.appendingPathComponent("install.zsh"))
        let install = try Installer.job(toolkit:dmg,bundle:base)
        precondition(install.arguments.isEmpty && install.environment == ["GPTK_DMG":dmg.path])
        print("PASS · folder selection, PE headers, Auto, installer isolation")
        try Data().write(to:backend.appendingPathComponent(".\(EngineName.file)-root"))
        try Data().write(to:runner)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:runner.path)
        // Emit a split FPS line via a harmless stand-in. It never executes the .exe.
        let stub = """
        [[ "$#" == 2 && ( "$1" == [1-9] || "$1" == 10 ) && -f "$2" ]] || exit 99
        [[ "$SVX_MOUSE_SENS" == 1.5 && "$SVX_METAL_FPS_OVERLAY" == 0 ]] || exit 98
        printf 'line one\nFPS_SAM'
        printf 'PLE t=55.0 duration=5 real=80 generated=60 queue=6 built=14\n'
        """
        try Data(stub.utf8).write(to:script)
        var lib = Library()
        lib.choose(5)
        try lib.add(files)
        try lib.add(exe)
        precondition(lib.games.count == 1 && lib.preset.id == 5)
        reject { _ = try Job.make(lib,check:false,bundle:base) }
        reject { try lib.add(script) }
        lib.engine = backend.path
        lib.options.sensitivity=1.5
        lib.options.hud=false
        try lib.save(to:settings)
        let old = try Library.load(from:settings)
        precondition(old.options.fullscreen == nil)
        lib.options.fullscreen=true
        try lib.save(to:settings)
        lib = try Library.load(from:settings)
        let kit = base.appendingPathComponent("resources")
        try fm.createDirectory(at:kit,withIntermediateDirectories:false)
        try fm.copyItem(at:script,to:kit.appendingPathComponent("Play Silvex.command"))
        for preset in Preset.all {
            lib.choose(preset.id)
            let job = try Job.make(lib,check:false,bundle:kit)
            precondition(job.arguments == [String(preset.id),exe.path])
            precondition(job.environment["SILVEX_FULLSCREEN"] == "1")
            precondition(job.environment["SVX_ROOT"] == backend.path)
            var measured: Sample?
            var queued: ShaderTick?
            try Session.run(job,queue:{ queued=$0 }) { measured=$0 }
            precondition(queued == ShaderTick(time:55,left:6,built:14))
            precondition(job.environment["SILVEX_SHADER_STATUS"] == "1")
            precondition(job.environment["SVX_METAL_CACHE"] == lib.cacheRoot?.path)
            precondition(measured?.real == 16 && measured?.total == 28)
        }
        let player = kit.appendingPathComponent("Play Silvex.command"), working = try Data(contentsOf:player)
        func ends(_ body:String) throws -> String {
            try Data(("cat <<'LOG'\n" + body + "\nLOG\nexit 1\n").utf8).write(to:player)
            defer { try? working.write(to:player) }
            do { try Session.run(try Job.make(lib,check:false,bundle:kit)) { _ in }; return "" } catch { return error.localizedDescription }
        }
        let logged = "\u{1B}[2m2026-12-23T22:15:18.948397Z\u{1B}[0m \u{1B}[32m INFO\u{1B}[0m HTTP connection blocked"
        let stopped = try ends("\(EngineName.folder): unhandled exception 0x80000003 at game\n" + logged), refused = try ends("Choose the main .exe.\n" + logged)
        precondition(stopped.hasPrefix("The game stopped unexpectedly"))
        // Copy Details keeps the crash itself, however much the game writes after it.
        try Data(("echo before; echo 'unhandled exception 0xc0000005 at Win'Mac-image.dll; echo '#0 first'; for i in {1..300}; do echo later $i; done; exit 1\n").utf8).write(to:player)
        do { try Session.run(try Job.make(lib,check:false,bundle:kit)) { _ in }; preconditionFailure() } catch {
            let text = Report.text("Reason",lines:(error as! Problem).lines)
            precondition(text.contains("before\nunhandled exception 0xc0000005 at silvex-image.dll\n#0 first\nlater 1") && text.contains("later 300") && !text.lowercased().contains("win"+"mac"),text)
        }
        try working.write(to:player)
        // The game's own list of files: whole, one missing, one that is only zeros, and a path that leads out of the folder.
        let shelf = kit.appendingPathComponent("shelf"), loose = shelf.appendingPathComponent("game.exe")
        try FileManager.default.createDirectory(at:shelf.appendingPathComponent("pack"),withIntermediateDirectories:true)
        precondition(GameFile.Contents(beside:loose).listed == 0 && GameFile.Contents(beside:loose).problem == nil)
        try Data(#"<Package><FileGroup SourcePath=".\" DestinationPath="\" Include="A.rpf" /><FileGroup SourcePath=".\" DestinationPath="\pack\" Include="b.ttpf" /><FileGroup SourcePath="." DestinationPath="\..\" Include="c.rpf" /></Package>"#.utf8).write(to:shelf.appendingPathComponent("layout_x.xml"))
        try Data("9FPR1".utf8).write(to:shelf.appendingPathComponent("A.rpf")); try Data("RDS5".utf8).write(to:shelf.appendingPathComponent("pack/b.ttpf"))
        precondition(GameFile.Contents(beside:loose).summary == "Game files: 2 of 2 listed, 9 bytes" && GameFile.Contents(beside:loose).problem == nil)
        try Data(count:8).write(to:shelf.appendingPathComponent("pack/b.ttpf")); try FileManager.default.removeItem(at:shelf.appendingPathComponent("A.rpf"))
        let gaps = GameFile.Contents(beside:loose)
        precondition(gaps.absent == ["A.rpf"] && gaps.damaged == ["pack/b.ttpf"] && gaps.problem!.contains(": 2 of its files"))
        precondition(refused == "Choose the main .exe.")
        let check = try Job.make(lib,check:true,bundle:kit)
        precondition(check.arguments == ["--check-runtime"])
        try Data().write(to:exe)
        reject { _ = try Job.make(lib,check:true,bundle:kit) }
        reject { _ = try Job.make(lib,check:false,bundle:kit) }
        try header.write(to:exe)
        let pinned = try Job.digest(script)
        lib.games.append(Game(name:"Linked",path:script.path,linkedHash:pinned))
        lib.selected=lib.games.last!.id
        lib.waitForShaders = true
        for n in 1...10 {
            lib.choose(n)
            let job = try Job.make(lib,check:false,bundle:kit)
            precondition(job.arguments == ["--silvex",String(n < 6 ? n : [3,4,5,5,3][n-6])])
            precondition(job.environment["SILVEX_FULLSCREEN"] == nil)
            precondition(job.environment[EngineName.fileBefore.uppercased()+"_METAL_FPS_OVERLAY"] == "1")
            precondition(job.environment[EngineName.fileBefore.uppercased()+"_METAL_CACHE"] == nil)
        }
        precondition(ShaderLoad.read("SILVEX_PREPARING 5633 8228") == ShaderLoad(made:5633,of:8228) && ShaderLoad.read("SILVEX_PREPARING 1 1")!.done)
        precondition(ShaderLoad.ahead("/a: b/shaders.rpf: 84 of 2697 pipelines to make (3%), 3 s; 84 Metal states resolved") == ShaderLoad(made:84,of:2697))
        precondition(ShaderLoad.ahead("Metal pipelines: all 2697 recent pipelines already cached")?.done == true)
        precondition(ShaderLoad.ahead("Indexing recent shader pack pipelines...") == nil && ShaderLoad.ahead("x: 9 of 3 pipelines to make (1%)") == nil)
        for bad in ["SILVEX_PREPARING 2 1","SILVEX_PREPARING -1 4","SILVEX_PREPARING 1","SILVEX_PREPARING 0 0","PREPARING 1 2"] { precondition(ShaderLoad.read(bad) == nil) }
        lib.waitForShaders = false
        let noPanel = try Job.make(lib,check:false,bundle:kit)
        precondition(noPanel.environment[EngineName.fileBefore.uppercased()+"_METAL_FPS_OVERLAY"] == "0")
        let safety = Store(preview:true)
        safety.library = lib
        precondition(safety.needsPlayPrompt(safety.game!))
        let fps = base.appendingPathComponent("work/fps")
        try fm.createDirectory(at:fps,withIntermediateDirectories:true)
        let guardFile = fps.appendingPathComponent("bench.sb")
        try Data("local".utf8).write(to:fps.appendingPathComponent("start.py"))
        try Data("profile".utf8).write(to:guardFile)
        safety.setAskBeforePlay(false)
        try safety.library.save(to:settings)
        let reopened = Store(preview:true)
        reopened.library = try Library.load(from:settings)
        precondition(!reopened.needsPlayPrompt(reopened.game!))
        var other = reopened.game!
        other.id = UUID()
        precondition(reopened.needsPlayPrompt(other))
        precondition(reopened.needsPlayPrompt(lib.games[0]))
        try Data("changed".utf8).write(to:guardFile)
        precondition(reopened.needsPlayPrompt(reopened.game!))
        try Data("profile".utf8).write(to:guardFile)
        reopened.setAskBeforePlay(true)
        precondition(reopened.needsPlayPrompt(reopened.game!))
        print("PASS · Play preference survives reopening and is scoped to one linked setup")
        try Data("Changed".utf8).write(to:script)
        reject { _ = try Job.make(lib,check:true,bundle:kit) }
        lib.removeCurrent()
        precondition(lib.games.count == 1 && lib.current?.path == exe.path && lib.preset.id == 10)
        lib.removeCurrent()
        precondition(lib.current == nil && fm.fileExists(atPath:exe.path))
        precondition(Sample.read("FPS_SAMPLE duration=0 real=1 generated=0") == nil)
        let saves = base.appendingPathComponent("Saves")
        let save = saves.appendingPathComponent("slot 01/example.sav")
        try fm.createDirectory(at:save.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data("fixture".utf8).write(to:save)
        let folder = try SaveCopy.backup(from:saves,into:base)
        precondition(fm.contentsEqual(atPath:save.path,andPath:folder.appendingPathComponent("slot 01/example.sav").path))
        reject { _ = try SaveCopy.backup(from:saves,into:saves) }
        try fm.createSymbolicLink(at:saves.appendingPathComponent("link"),withDestinationURL:exe)
        reject { _ = try SaveCopy.backup(from:saves,into:base) }
        // Exercise the bridge-only format, linked HUD samples and a warm empty queue.
        precondition(ShaderTick.read("SHADER_SAMPLE t=nan queue=2 built=3") == nil)
        precondition(ShaderTick.read("SHADER_SAMPLE t=1.0 queue=-1 built=3") == nil)
        precondition(ShaderTick.read("FPS_SAMPLE duration=5 real=10 generated=0") == nil)
        var stats = ShaderQueue()
        stats.receive(ShaderTick.read("SHADER_SAMPLE t=1 queue=120 built=30")!)
        precondition(stats.eta == nil && stats.percent == "20%")
        stats.receive(ShaderTick.read("FPS_SAMPLE t=6 queue=100 built=50 real=10 generated=0")!)
        precondition(stats.eta == 25 && !stats.settled)
        stats.receive(ShaderTick(time:11,left:0,built:150))
        precondition(!stats.settled)
        stats.receive(ShaderTick(time:12,left:4,built:150))
        precondition(!stats.settled && stats.eta == nil)
        stats.receive(ShaderTick(time:14,left:0,built:154))
        stats.receive(ShaderTick(time:19,left:0,built:154))
        precondition(stats.settled && stats.fraction == 1)
        stats.receive(ShaderTick(time:22,left:8,built:155))
        precondition(!stats.settled && stats.eta == nil)
        stats.receive(ShaderTick(time:34,left:0,built:155))
        stats.receive(ShaderTick(time:54,left:0,built:155))
        precondition(!stats.settled)
        let store = Store(preview:true)
        store.library.waitForShaders = true
        store.beginTracking()
        precondition(store.waiting)
        store.receive(ShaderTick(time:2,left:0,built:0))
        store.receive(ShaderTick(time:7,left:0,built:0))
        precondition(store.waiting)
        store.receive(ShaderTick(time:12,left:0,built:0))
        precondition(!store.waiting && store.shaders.settled)
        store.receive(ShaderTick(time:17,left:9,built:0))
        precondition(!store.waiting && !store.shaders.settled)
        store.endTracking()
        precondition(store.shaders.latest == nil)
        store.library.waitForShaders = false
        store.beginTracking()
        precondition(!store.waiting)
        store.endTracking()
        let metal = base.appendingPathComponent("Test cache")
        let family = metal.appendingPathComponent("metal-cache-v1-f1010")
        let ir = family.appendingPathComponent("ir")
        let newer = metal.appendingPathComponent("metal-cache-m4-v2-f1010-c0123456789abcdef-hd")
        try fm.createDirectory(at:newer,withIntermediateDirectories:true)
        try Data("more".utf8).write(to:newer.appendingPathComponent("pipelines-m-01.metallib"))
        try Data("ignore".utf8).write(to:newer.appendingPathComponent("temporal-scaler.key"))
        let recognised = try ShaderCache.measure(metal)
        precondition(recognised.files == 1 && recognised.bytes == 4)
        try fm.removeItem(at:newer)
        try fm.createDirectory(at:ir,withIntermediateDirectories:true)
        let file = ir.appendingPathComponent(String(repeating:"a",count:64)+".ir")
        try Data("shader".utf8).write(to:file)
        try Data("pipeline".utf8).write(to:family.appendingPathComponent("pipelines.metallib"))
        try Data("ignore".utf8).write(to:ir.appendingPathComponent("unrelated.exe"))
        try Data("ignore".utf8).write(to:metal.appendingPathComponent("slot.sav"))
        let original = try ShaderCache.measure(metal)
        precondition(original.files == 2 && original.bytes == 14)
        let saved = try ShaderCache.backup(metal,into:base)
        let copied = try ShaderCache.measure(saved)
        precondition(original == copied && !fm.fileExists(atPath:saved.appendingPathComponent("slot.sav").path))
        precondition(!fm.fileExists(atPath:saved.appendingPathComponent("metal-cache-v1-f1010/ir/unrelated.exe").path))
        reject { _ = try ShaderCache.backup(metal,into:ir) }
        let evil = ir.appendingPathComponent(String(repeating:"b",count:64)+".ir")
        try fm.createSymbolicLink(at:evil,withDestinationURL:exe)
        reject { _ = try ShaderCache.backup(metal,into:base) }
        print("PASS · shader queue, warm start, ETA, stale/reset conditions, wait panel lifecycle, selective cache copy")
        print("PASS · Library, 4 presets plus legacy compatibility, 2 launch routes, linked integrity, settings, FPS parsing, safe save copy")
        // A frozen 1.2 fixture exercises absent keys, a disconnected external
        // drive and a game-specific preset. No access to the real home directory.
        let v1 = base.appendingPathComponent("OldLibrary.json")
        let v1ID = "00112233-4455-6677-8899-AABBCCDDEEFF"
        let fixture = Data("""
        {"games":[{"id":"\(v1ID)","name":"Original","preset":3,"path":"/Volumes/Absent/\(exe.lastPathComponent)","saves":"/Volumes/Absent/Slots"}],"selected":"\(v1ID)","engine":"/Original/Engine","defaultPreset":4,"options":{"sensitivity":1.75,"mouse":true,"smoothing":false,"hud":true,"fullscreen":true},"waitForShaders":true}
        """.utf8)
        try fixture.write(to:v1)
        var migrated = try Library.openForUpgrade(at:v1)
        let snapshot = base.appendingPathComponent("Library.before-2.0.json")
        let originalBytes = try Data(contentsOf:v1)
        precondition(originalBytes == fixture)
        precondition(migrated.graphics == Graphics(preset:3) && migrated.options.fullscreen == true)
        precondition(migrated.current?.id == UUID(uuidString:v1ID) && migrated.options.sensitivity == 1.75)
        try migrated.relocate(exe)
        precondition(migrated.current?.saves == "/Volumes/Absent/Slots" && migrated.current?.path == exe.path)
        precondition(migrated.engine == "/Original/Engine" && migrated.waitsForQueue)
        migrated.beginProfile()
        migrated.endProfile(success:true)
        migrated.graphics = Graphics(preset:5,output:.full,scale:75,sharpness:45,generation:false,extraDetail:true)
        migrated.input.zone = 20
        migrated.input.buttons = InputSettings.swapping("ABXYLR",in:InputSettings.pad,index:0,key:"B")
        migrated.input.keys = InputSettings.swapping(InputSettings.keyboard,in:InputSettings.keyboard,index:0,key:"S")
        migrated.input.gain = 150
        migrated.input.sound = true
        migrated.beginProfile()
        try migrated.save(to:v1)
        migrated = try Library.openForUpgrade(at:v1)
        let archived = try Data(contentsOf:snapshot)
        precondition(archived == fixture && migrated.format == 2)
        precondition(migrated.current?.pendingProfile == migrated.graphics && migrated.current?.previous == Graphics(preset:3))
        migrated.endProfile(success:false)
        precondition(migrated.current?.previous == Graphics(preset:3) && migrated.current?.pendingProfile == nil)
        let keep = migrated.current!.id
        migrated.engine = backend.path
        let custom = try Job.make(migrated,check:false,bundle:kit).environment
        precondition(custom["SILVEX_FG"] == "0" && custom["SILVEX_OUTPUT"] == "1920x1080")
        precondition(custom["SILVEX_KEYS"]?.hasPrefix("SAWD") == true && custom["SILVEX_BUTTONS"] == "BAXYLR")
        precondition(custom["SILVEX_STICK"] == "1.5" && custom["SVX_STICK_DEADZONE"] == "0.2")
        precondition(custom["SILVEX_SHARP"] == "45" && custom["SILVEX_SCALE"] == "66")
        precondition(custom["SVX_AUDIO_RT"] == nil && custom["SILVEX_DETAIL"] == "1")
        var soft = Graphics(preset:7)
        precondition(soft.environment["SILVEX_SCREEN_SCALE"] == nil && !soft.custom)
        soft.sharpScreen = false
        precondition(soft.environment["SILVEX_SCREEN_SCALE"] == "0" && soft.custom)
        precondition(!Installer.hasAudioUpdate(at:backend))
        try Data().write(to:backend.appendingPathComponent(".silvex-audio"))
        precondition(Installer.hasAudioUpdate(at:backend) && Installer.stage("SX_STEP Adding smooth audio support") != nil)
        precondition(!Installer.hasSmoothUpdate(at:backend))
        try Data().write(to:backend.appendingPathComponent(".silvex-smooth"))
        precondition(Installer.hasSmoothUpdate(at:backend) && Installer.stage("SX_STEP Adding 60 Hz frame generation") != nil)
        precondition(!Installer.hasSteadyUpdate(at:backend) && Installer.stage("SX_STEP Updating the engine source") != nil)
        try Data().write(to:backend.appendingPathComponent(".silvex-steady"))
        precondition(Installer.hasSteadyUpdate(at:backend))
        migrated.games.append(Game(name:"Other",path:"other.exe",preset:1))
        migrated.selected = migrated.games.last!.id
        precondition(migrated.graphics.output == .hd)
        migrated.selected = keep
        precondition(migrated.graphics.output == .full)
        migrated.choose(1)
        precondition(!migrated.graphics.custom && !migrated.graphics.fg)
        let corrupt = Data("{bad json}".utf8)
        try corrupt.write(to:v1)
        reject { _ = try Library.openForUpgrade(at:v1) }
        let after = try Data(contentsOf:v1)
        precondition(after == corrupt)
        print("PASS · 1.2 migration, backup, offline paths, relocation, recovery and per-game graphics")
        precondition(Graphics.auto(chip:"Apple M5",memory:16,modern:true) == Graphics(preset:7))
        precondition(Graphics.auto(chip:"Apple M5 Pro",memory:24,modern:true) == Graphics(preset:8))
        Graphics.easy = false
        precondition(Graphics(preset:7).output == .full && Graphics(preset:7).fg && Graphics(preset:7).render == "864 × 480")
        Graphics.easy = true
        var warm = Graphics(preset:7)
        precondition(!warm.custom && warm.frames == 4 && warm.resolvedRate(fanless:true) == 15 && warm.environment["SILVEX_FG_MULTIPLIER"] == "4")
        precondition(warm.environment["SILVEX_STEADY_EDGES"] == "1" && warm.environment["SILVEX_SMOOTH_LIGHT"] == "1" && !Graphics(preset:6).edges)
        precondition(warm.percent == 50 && warm.sharpen == 20 && warm.environment["SILVEX_SMOOTH_GLASS"] == "1" && Graphics(preset:8).percent == 60)
        warm.steadyEdges = false
        precondition(warm.custom && warm.environment["SILVEX_STEADY_EDGES"] == nil && warm.environment["SILVEX_SMOOTH_LIGHT"] == "1")
        warm.steadyEdges = nil; warm.generate(2)
        precondition(warm.custom && warm.frames == 2 && warm.resolvedRate(fanless:true) == 20)
        warm.generate(4)
        precondition(warm.multiplier == nil && warm.frames == 4)
        var hot = Graphics.refined(.find(6)); hot.generate(2)
        guard hot.pacing == 0, hot.frames == 2, !hot.tooHot, hot.resolvedRate(fanless:true) == 20 else { fatalError("Frame generation keeps a limit that overheats") }
        hot.presentHz = 40
        guard hot.tooHot else { fatalError("No warning about a limit that overheats") }
        hot.generate(4)
        guard hot.pacing == 0, hot.resolvedRate(fanless:true) == 15 else { fatalError("4x keeps a limit that overheats") }
        hot.presentHz = 15; hot.generate(4); hot.generate(2)
        guard hot.pacing == 15 else { fatalError("A limit the Mac holds was taken away") }
        hot = .refined(.find(6)); hot.generate(1)
        guard hot.pacing == 40, !hot.tooHot else { fatalError("Native 40 lost its limit") }
        Graphics.easy = false
        var paced = Graphics(preset:7)
        precondition(paced.frames == 2 && paced.pacing == 0 && paced.environment["SILVEX_FG_MULTIPLIER"] == "2")
        paced.generate(3); paced.presentHz = 20
        precondition(paced.fg && paced.custom && paced.frames == 3 && paced.motion.contains("60 FPS") && paced.environment["SILVEX_FG_MULTIPLIER"] == "3")
        paced = try JSONDecoder().decode(Graphics.self,from:JSONEncoder().encode(paced))
        precondition(paced.frames == 3 && paced.pacing == 20)
        paced.multiplier = 9; paced.presentHz = 35
        precondition(paced.frames == 4 && paced.pacing == 0)
        paced.generate(1)
        precondition(!paced.fg && paced.frames == 1 && paced.environment["SILVEX_FG"] == "0" && paced.environment["SILVEX_FG_MULTIPLIER"] == nil)
        precondition(!Graphics(preset:7).custom && !Graphics(preset:6).fg && Graphics.refined(.find(6)).pacing == 40)
        precondition(Graphics(preset:4).output == .hd && !Graphics(preset:4).custom)
        precondition(Graphics.auto(chip:"Apple M5 Max",memory:36,modern:true).output == .full)
        precondition(Graphics.auto(chip:"Apple M3 Max",memory:36,modern:false).output == .hd)
        precondition(Graphics(preset:4,scale:999).percent == 100)
        precondition(InputSettings.validated("AAAYLR",InputSettings.pad) == "ABXYLR")
        var measure = Benchmark()
        for n in 0...6 {
            measure.record(Sample(real:15,total:30,duration:5,time:Double(n)*5),settled:true,constrained:false)
        }
        precondition(measure.seconds == 30)
        measure.record(Sample(real:20,total:40,duration:5,time:35),settled:false,constrained:false)
        precondition(measure.seconds == 0)
        for n in 0...12 {
            measure.record(Sample(real:15,total:30,duration:5,time:40+Double(n)*5),settled:true,constrained:false)
        }
        precondition(measure.complete && measure.adviseLower && measure.rendered == 15 && measure.displayed == 30)
        precondition(Graphics(preset:4).lighter.percent == 70)
        var autosave = Game(name:"Example",path:exe.path,saves:saves.path)
        try fm.removeItem(at:saves.appendingPathComponent("link"))
        let copy = try SaveCopy.automatic(autosave,root:base)!
        precondition(fm.contentsEqual(atPath:save.path,andPath:copy.appendingPathComponent("slot 01/example.sav").path))
        // Unchanged saves need no second copy, changed ones get it, and more than ten are fine.
        precondition(try! SaveCopy.automatic(autosave,root:base)!.lastPathComponent == copy.lastPathComponent)
        let copies = copy.deletingLastPathComponent(), firstSave = try Data(contentsOf:save)
        for n in 0..<12 { try fm.createDirectory(at:copies.appendingPathComponent("Silvex 2001-01-\(n)"),withIntermediateDirectories:false) }
        try Data("changed".utf8).write(to:save)
        let changedCopy = try SaveCopy.automatic(autosave,root:base)!
        precondition(changedCopy.lastPathComponent != copy.lastPathComponent && fm.contentsEqual(atPath:save.path,andPath:changedCopy.appendingPathComponent("slot 01/example.sav").path))
        // A copy that fails leaves nothing behind.
        let shut = saves.appendingPathComponent("slot 01/shut.sav")
        try Data("x".utf8).write(to:shut)
        try fm.setAttributes([.posixPermissions:0],ofItemAtPath:shut.path)
        let before = try fm.contentsOfDirectory(atPath:copies.path).sorted()
        reject { _ = try SaveCopy.automatic(autosave,root:base) }
        precondition(try! fm.contentsOfDirectory(atPath:copies.path).sorted() == before)
        try fm.removeItem(at:shut)
        try firstSave.write(to:save)
        // Stop ends a program, what it started, and one that will not listen.
        precondition(Running.family(of:5,in:[5:1,6:5,7:6,8:5,9:1]) == [7,8,6,5] && Running.family(of:0,in:[2:0]).isEmpty)
        for script in ["sleep 60 & wait","trap '' TERM; while :; do sleep 1; done"] {
            let stubborn = Process()
            stubborn.executableURL = URL(fileURLWithPath:"/bin/sh")
            stubborn.arguments = ["-c",script]
            try stubborn.run()
            usleep(300_000)
            let all = Running.family(of:stubborn.processIdentifier,in:Running.parents())
            precondition(all.count == 2)
            Running.begin(stubborn.processIdentifier)
            Running.stop(under:base)
            stubborn.waitUntilExit()
            Running.end()
            usleep(100_000)
            precondition(kill(all[0],0) != 0)
        }
        print("PASS · unchanged, many and failed backups, stopping a program that hangs")
        autosave.saves = base.path
        reject { _ = try SaveCopy.automatic(autosave,root:base) }
        // A game without saves, or with a folder that is gone, still plays.
        let none = base.appendingPathComponent("No saves yet")
        autosave.saves = none.path
        precondition(try! SaveCopy.automatic(autosave,root:base) == nil)
        try fm.createDirectory(at:none.appendingPathComponent("7952987A/temp"),withIntermediateDirectories:true)
        precondition(try! SaveCopy.automatic(autosave,root:base) == nil)
        precondition(try! SaveCopy.automatic(Game(name:"New",path:exe.path),source:none,root:base) == nil)
        do { _ = try SaveCopy.backup(from:none,into:base); preconditionFailure() } catch { precondition(error is NothingToBackUp) }
        let kept = try SaveCopy.automatic(Game(name:"New",path:exe.path),source:saves,root:base)!
        precondition(fm.contentsEqual(atPath:save.path,andPath:kept.appendingPathComponent("slot 01/example.sav").path))
        print("PASS · performance suggestions, measured FPS, shader resets, mapping, automatic backups, playing without saves")
        // Automatic stays until the player changes something, and comes back when asked.
        var auto = Library(games:[Game(name:"A",path:exe.path),Game(name:"B",path:exe.path)])
        auto.selected = auto.games[1].id
        precondition(!auto.automatic)
        auto.automatic = true
        precondition(auto.automatic && auto.graphics == auto.suggestedGraphics && auto.games[0].automatic == nil)
        auto.graphics.water = 2
        precondition(!auto.automatic && auto.graphics.environment["SILVEX_WATER"] == "2" && auto.graphics.custom)
        auto.automatic = true
        precondition(auto.graphics.waterLevel == 0 && auto.graphics.environment["SILVEX_WATER"] != "2")
        auto.games[1].graphics = Graphics(preset:9)
        auto.games[1].automatic = true
        auto.selected = auto.games[0].id
        auto.refreshAutomatic()
        precondition(auto.selected == auto.games[0].id && auto.games[1].graphics?.preset == Graphics.auto().preset && auto.games[0].automatic == nil)
        let again = try JSONDecoder().decode(Library.self,from:JSONEncoder().encode(auto))
        precondition(again.games[1].automatic == true)
        var world = Graphics(preset:7)
        precondition(world.viewPercent == 50 && world.trafficPercent == 35 && world.waterLevel == 0 && Graphics(preset:8).waterLevel == 0 && Graphics(preset:9).waterLevel == 0)
        // No choice may ask for a picture the game cannot start with.
        for output in Output.allCases where !output.largeOutput { for level in 0...2 {
            var big = Graphics(preset:9,output:output,scale:100); big.water = level
            let pixels = Double(big.percent)/100*Double(output.width) * Double(big.percent)/100*Double(output.rawValue)
            precondition(pixels <= (level == 2 ? 1200*672:1280*720), "\(output) \(level) \(big.percent)")
            precondition(big.environment["SILVEX_SCALE"] == String(big.most))
        } }
        precondition(Graphics(preset:9).render == "1264 × 720" && Graphics(preset:9).render == Preset.find(9).resolution)
        world.crowds = 80; world.viewDistance = 500
        precondition(world.environment["SILVEX_CROWD"] == "80" && world.environment["SILVEX_DRAW"] == "150" && world.environment["SILVEX_TRAFFIC"] == nil)
        precondition(Graphics(preset:7).resolvedRate(fanless:true) == 20 && Graphics(preset:7).resolvedRate(fanless:false) == nil)
        var look = Graphics(preset:7)
        precondition(!look.touched && look.environment.keys.allSatisfy { !["SILVEX_FG_METHOD","SILVEX_STEADY_EDGES","SILVEX_PLANTS"].contains($0) })
        look.method = .fast; look.steadyEdges = true; look.smoothLight = false; look.heatHaze = false; look.richPlants = true
        let sent = look.environment
        precondition(look.custom && sent["SILVEX_FG_METHOD"] == "fast" && sent["SILVEX_STEADY_EDGES"] == "1" && sent["SILVEX_HEAT_HAZE"] == "0" && sent["SILVEX_PLANTS"] == "1" && sent["SILVEX_SMOOTH_LIGHT"] == nil)
        look.generate(1)
        let back = try JSONDecoder().decode(Graphics.self,from:JSONEncoder().encode(look))
        precondition(look.environment["SILVEX_FG_METHOD"] == nil && back == look)
        var log = PlayLog()
        log.add(Sample(real:20,total:40,duration:10,time:1)); log.add(Sample(real:10,total:20,duration:10,time:2))
        precondition(log.seconds == 20 && log.rendered == 15 && log.shown == 30 && PlayLog.length(3720) == "1 h 2 min")
        let apps = OpenApps.pick([OpenApp(id:1,name:"Small",bytes:90<<20,browser:false),OpenApp(id:2,name:"Chat",bytes:500<<20,browser:false),OpenApp(id:3,name:"Web",bytes:3<<30,browser:true)])
        precondition(apps.map(\.id) == [3,2] && OpenApp.size(3<<30) == "3.0 GB" && OpenApp.size(500<<20) == "500 MB")
        precondition(OpenApps.isBrowser("com.brave.Browser") && OpenApps.isBrowser("com.apple.Safari") && !OpenApps.isBrowser("com.apple.TextEdit") && !OpenApps.isBrowser(nil))
        precondition(OpenApps.memory(of:[getpid()])[getpid()] ?? 0 > 1<<20)
        let quiet = try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(Options()))
        precondition(quiet.appWarning == nil)
        print("PASS · automatic graphics with overrides, water, world, the last session and open apps")
    }

    static func largeOutputTests() throws {
        let able = Graphics.supportsLargeOutput
        defer { Graphics.supportsLargeOutput = able }
        Graphics.supportsLargeOutput = true
        var g = Graphics(preset:7,output:.full,scale:45)
        g.show(.uhd)
        precondition(g.scale == nil && g.percent == 58 && g.most == 66)
        var env = g.environment
        precondition(env["SILVEX_OUTPUT"] == "3840x2160" && env["SILVEX_UPSCALER_MODE"] == "balanced" && env["SILVEX_SCALE"] == nil)
        g.scale = 100
        precondition(g.environment["SILVEX_SCALE"] == "66")
        g.output = .qhd
        precondition(g.environment["SILVEX_SCALE"] == "100" && g.environment["SILVEX_OUTPUT"] == "2560x1440")
        precondition(Output.uhd.lower == .qhd && Output.qhd.lower == .full && Output.full.lower == .plus && Output.plus.lower == .hd && Output.hd.lower == .hd)
        g = Graphics(preset:7,output:.uhd); g.upscalerMode = .quality
        let kept = try JSONDecoder().decode(Graphics.self,from:JSONEncoder().encode(g))
        precondition(kept == g)
        let old = try JSONDecoder().decode(Graphics.self,from:Data(#"{"preset":7,"output":1080,"scale":59}"#.utf8))
        precondition(old.output == .full && old.scale == 59 && old.upscalerMode == nil)
        // A choice from another Mac never starts the large profile here.
        Graphics.supportsLargeOutput = false
        env = g.environment
        precondition(env["SILVEX_OUTPUT"] == "1920x1080" && env["SILVEX_UPSCALER_MODE"] == nil && Int(env["SILVEX_SCALE"]!)! <= 66)
        print("PASS · 1440p and 4K: render limits, saved settings, Macs that cannot run them")
    }

    @MainActor static func restoreTests(_ base:URL) throws {
        var lib = Library()
        lib.games = [Game(name:"One",path:"/Example/one.exe")]
        lib.selected = lib.games[0].id
        lib.automatic = true
        let chosen = lib.graphics
        lib.beginProfile()
        lib.graphics.water = 1 // changed while the game runs: that run was still Silvex's choice
        lib.endProfile(success:true)
        lib.graphics = Graphics.refined(.find(6))
        lib.restorePrevious()
        precondition(lib.automatic && lib.graphics == chosen)
        // After an update Automatic may mean other graphics. The ones that worked come back, not the new ones.
        var other = chosen; other.scale = chosen.percent == 70 ? 65 : 70
        lib.edit { $0.previous = other; $0.previousAutomatic = true }
        lib.restorePrevious()
        precondition(!lib.automatic && lib.graphics == other)
        lib.beginProfile(); lib.endProfile(success:true)
        lib.automatic = true
        lib.beginProfile(); lib.endProfile(success:false)
        lib.restorePrevious()
        precondition(!lib.automatic && lib.graphics == other && lib.current?.pendingAutomatic == nil)
        // Libraries of earlier versions have none of this and open as before.
        let old = try JSONDecoder().decode(Game.self,from:Data(#"{"id":"7B0C2C1E-4F6A-4B0E-9E9B-1D2F3A4B5C6D","name":"A","path":"/a","preset":7,"saves":""}"#.utf8))
        precondition(old.previousAutomatic == nil)
        // A shared code can name a method this Mac does not have.
        let own = FrameMethod.own
        defer { FrameMethod.own = own }
        var shared = Graphics(preset:7); shared.method = .fast
        FrameMethod.own = false
        precondition(shared.making == .metalfx && shared.environment["SILVEX_FG_METHOD"] == "metalfx" && shared.method == .fast)
        FrameMethod.own = true
        precondition(shared.making == .fast && shared.environment["SILVEX_FG_METHOD"] == "fast")
        let room = base.appendingPathComponent("lease")
        try withExtendedLifetime(PlayLease(directory:room)) { reject { _ = try PlayLease(directory:room) } }
        _ = try PlayLease(directory:room)
        print("PASS · the last good run comes back as it was chosen, one copy of Silvex at a time")
    }

    @MainActor static func performanceTests(_ base:URL) throws {
        precondition(Preset.visible.map(\.id) == [6,7,8,10,9] && Preset.visible.map(\.position) == [1,2,3,4,5])
        let low = Graphics(preset:10)
        precondition(!low.custom && !low.fg && low.output == .hd && low.render == "768 × 432" && low.resolvedRate(fanless:false) == 30 && low.viewPercent == 40)
        let game = Game(name:"game_example_master",path:"original.exe",preset:2)
        precondition(game.homeTitle == "Your game" && game.name == "game_example_master")
        precondition(Game(name:"game example master",path:"a.exe").homeTitle == "Your game" && Game(name:"Another game",path:"a.exe").homeTitle == "Another game")
        var lib = Library(games:[game])
        precondition(lib.graphics.percent == 40)
        let store = Store(preview:true)
        store.library = lib
        let smooth = store.speedProfile
        precondition(smooth.render == "768 × 432" && smooth.percent == 40 && smooth.pacing == 40)
        precondition(smooth.lightWorld == true && !smooth.fg && smooth.environment["SILVEX_FG"] == "0")
        precondition(Graphics.refined(.find(1)).render == "832 × 464")
        precondition(Graphics.refined(.find(3),linked:true).pacing == 0)
        store.applyPerformance(smooth)
        precondition(store.library.graphics == smooth && store.profileLabel == "Native 40")
        store.undoPerformance()
        precondition(store.library.graphics == Graphics(preset:2))
        precondition(store.profileLabel == "Legacy")
        store.applyPerformance(smooth)
        store.busy = "Testing"
        store.undoPerformance()
        precondition(store.library.graphics == smooth)
        store.beginTracking()
        store.receive(ShaderTick(time:0,left:0,built:500))
        store.receive(ShaderTick(time:6,left:0,built:500))
        let us = ([50000]+[Int](repeating:25000,count:38)).map(String.init).joined(separator:",")
        let line = "FPS_SAMPLE t=6 duration=1 real=39 generated=0 queue=0 built=500 max_ms=50 us=" + us
        let sample = Sample.read(line)!
        precondition(sample.intervals?.count == 39)
        precondition(Sample.read(line+",")?.intervals == nil && Sample.read(line+"0")?.intervals == nil)
        precondition(Sample.read(line.replacingOccurrences(of:"real=39",with:"real=38"))?.intervals == nil)
        store.handleSample(sample)
        store.startMeasurement()
        for t in 7...67 {
            var next = sample
            next.time = Double(t)
            store.receive(ShaderTick(time:Double(t),left:0,built:500))
            store.handleSample(next)
        }
        precondition(!store.measuring && store.runs.count == 1)
        let report = store.runs[0]
        precondition(report.fps == 39 && report.gap == 50 && report.low == 20 && report.cleanTarget)
        store.endTracking()
        store.busy = ""
        lib = try JSONDecoder().decode(Library.self,from:JSONEncoder().encode(store.library))
        precondition(lib.current?.results?.first?.low == 20 && lib.current?.beforeOptimization?.preset == 2)
        var test = Benchmark(length:.sustained)
        for i in 0...900 {
            test.record(Sample(real:27,total:54,duration:1,time:Double(i),gap:95),
                        settled:i != 140,constrained:i == 222,thermal:i == 650,gpu:92,measuringShaders:i == 140)
        }
        precondition(test.complete && test.seconds == 900 && test.shaderTime == 1 && test.pressure)
        let result = RunReport(test,profile:smooth)!
        precondition(result.generated && !result.reached && result.gpu == 92 && result.low == nil)
        precondition(result.memory && result.hot && result.next(linked:false) == nil)
        var quick = Benchmark()
        for n in 0...60 {
            quick.record(Sample(real:28,total:28,duration:1,time:Double(n)),settled:true,constrained:false,gpu:96)
        }
        let under = RunReport(quick,profile:Graphics.refined(.find(3)))!
        precondition(quick.adviseLower && under.next(linked:false)?.percent == 65)
        precondition(RunReport(quick,profile:Graphics(preset:4,generation:false))?.next(linked:false)?.pacing == 40)
        // A fanless Mac is held to 15 or 20 rendered frames. Holding that is a pass, and never a reason to turn frame generation off.
        func capped(_ rate:Double,_ profile:Graphics) throws -> RunReport {
            var run = Benchmark()
            for n in 0...60 { run.record(Sample(real:rate,total:rate*2,duration:1,time:Double(n)),settled:true,constrained:false,gpu:70) }
            return RunReport(run,profile:profile,engine:"1.3-8")!
        }
        let air = Graphics(preset:7,presentHz:20,multiplier:2)
        let held = try capped(19.5,air), slow = try capped(12,air)
        precondition(held.limit == 20 && held.reached && held.next(linked:false) == nil && held.observation.hasPrefix("Held its limit of 20"))
        var plain = Graphics(preset:7,generation:false,presentHz:20)
        plain.steadyEdges = true
        var alone = Benchmark()
        for n in 0...60 { alone.record(Sample(real:19.5,total:19.5,duration:1,time:Double(n)),settled:true,constrained:false,gpu:70) }
        let without = RunReport(alone,profile:plain)!
        precondition(without.limit == 20 && without.reached && without.observation == "Held its limit of 20 rendered FPS.")
        precondition(!slow.reached && slow.next(linked:false)?.fg == true && slow.next(linked:false) != air)
        var step:Graphics? = air, steps = 0
        while let now = step { precondition(now.fg); step = try capped(12,now).next(linked:false); steps += 1; precondition(steps < 12) }
        precondition(result.limit == nil && result.engine == nil)
        // Runs saved by earlier versions still open, without an engine.
        var saved = try JSONSerialization.jsonObject(with:JSONEncoder().encode(held)) as! [String:Any]
        saved["engine"] = nil
        precondition(try! JSONDecoder().decode(RunReport.self,from:JSONSerialization.data(withJSONObject:saved)).engine == nil)
        quick.reset()
        quick.record(sample,settled:true,constrained:false)
        quick.record(Sample(real:40,total:40,duration:1,time:9),settled:true,constrained:false)
        precondition(quick.seconds == 0 && !quick.complete)
        quick.record(Sample(real:40,total:40,duration:1,time:.nan),settled:true,constrained:false)
        precondition(!quick.started)
        print("PASS · 2.1 home, four profiles, undo, timing parser, real 1% lows, 15-minute samples, per-game reports and 35 FPS advice")
    }

    @MainActor static func progressTests(_ base:URL) throws {
        let root = base.appendingPathComponent("Build with spaces")
        let target = root.appendingPathComponent("target")
        let fm = FileManager.default
        let start = Date(timeIntervalSince1970:1_700_000_000)
        let reader = SetupReader(root:root, now:start)
        func time(_ seconds:Int) -> Date { start.addingTimeInterval(Double(seconds)) }
        func write(_ file:String, _ text:String, _ when:Int) throws {
            let url = target.appendingPathComponent(file)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(text.utf8).write(to:url)
            try fm.setAttributes([.modificationDate:time(when)],ofItemAtPath:url.path)
        }
        let first=reader.snapshot(now:time(1))
        precondition(first.phase == .prepare && first.percent == nil)
        precondition(Installer.stage("SX_STEP /private/local/path") == nil)
        precondition(Installer.stage("==> building the x86_64 libraries Wine needs") == "Building libraries")
        precondition(Installer.stage("==> building CrossOver Wine (about 30 minutes the first time)") == "Building Wine")
        precondition(Installer.stage("==> adding D3DMetal from sample.dmg") == "Preparing Apple graphics")
        precondition(Installer.stage("==> building \(EngineName.folderBefore)") == "Building the engine")
        precondition(Installer.stage("==> building the Metal bridge") == "Building the Metal bridge")
        reader.record("Building libraries",now:time(2))
        try write("deps-x86/lib/libgmp.10.dylib","lib",3)
        try write("deps-x86/lib/libnettle.8.9.dylib","lib",4)
        try fm.createSymbolicLink(atPath:target.appendingPathComponent("deps-x86/lib/libnettle.8.dylib").path,
                                  withDestinationPath:"libnettle.8.9.dylib")
        let libs = reader.snapshot(now:time(6))
        precondition(libs.completed == 2 && libs.total == 5)
        let dir = "crossover/build/"
        try write(dir+"make.log","previous run",-60)
        try write(dir+"install.log","previous run",-50)
        reader.record("Building Wine",now:time(10))
        let stale = reader.snapshot(now:time(10))
        precondition(stale.title == "Building Wine" && stale.fraction == nil)
        try write(dir+"make.log","busy",11)
        try write(dir+"compile_commands.json","[",11)
        precondition(reader.snapshot(now:time(12)).fraction == nil)
        try write(dir+"compile_commands.json",#"[{"output":"../escape.o"}]"#,12)
        precondition(reader.snapshot(now:time(12)).fraction == nil)
        let paths = (1...200).map { ["output":"objects/\($0).o"] }
        try write(dir+"compile_commands.json",String(decoding:try JSONEncoder().encode(paths),as:UTF8.self),13)
        try write(dir+"objects/1.o","",13)
        try write(dir+"objects/other.o","ignore",13)
        precondition(reader.snapshot(now:time(13)).completed == 0)
        for i in 1...120 {
            try write(dir+"objects/\(i).o","OK",13+i)
            if i%30 == 0 { _ = reader.snapshot(now:time(13+i)) }
        }
        let wine = reader.snapshot(now:time(133))
        precondition(wine.completed == 120 && wine.total == 200 && wine.percent == "60.0%")
        precondition(wine.estimate == 80 && wine.elapsed == 133 && !wine.paused)
        let quiet = reader.snapshot(now:time(225))
        precondition(quiet.paused && quiet.estimate == nil)
        try write(dir+"make.log","still busy",226)
        precondition(!reader.snapshot(now:time(227)).paused)
        try write(dir+"install.log","linking",228)
        let install = reader.snapshot(now:time(229))
        precondition(install.title == "Installing Wine" && install.percent == nil && install.estimate == nil)
        reader.record("Preparing Apple graphics",now:time(230))
        reader.record("Building the engine",now:time(231))
        reader.record("Building libraries",now:time(232))
        precondition(reader.snapshot(now:time(232)).phase == .engine)
        reader.record("Checking the finished build",now:time(233))
        precondition(reader.snapshot(now:time(234)).phase == .verify)
        let store = Store(preview:true)
        store.installing = true
        store.setupProgress = wine
        store.autoPlay = true
        store.pendingGame = UUID()
        store.skipAutoPlay()
        precondition(!store.autoPlay && store.pendingGame == nil && store.installing)
        precondition(store.readyLabel.contains("60.0%"))
        store.installing = false
        store.beginTracking()
        precondition(store.readyLabel.contains("Starting the engine"))
        store.receive(ShaderTick(time:1,left:150,built:50))
        precondition(store.readyLabel.contains("25%"))
        store.endTracking()
        print("PASS · live stages, library symlinks, scoped Wine counts, retries, stale activity, ETA, skip and game startup")
    }

    /// Setup must look for the engine where its script puts it, on every macOS, and say what stopped it.
    static func reasonTests() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Silvex-reason-\(UUID().uuidString)")
        defer { try? fm.removeItem(at:folder) }
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        func write(_ macOS: String) throws { try Data("version=1.2-1\nmacos=\(macOS)\nfiles=3\nsha256=\(String(repeating:"a",count:64))\n".utf8).write(to:folder.appendingPathComponent("Engine.txt")) }
        // stack.zsh and the app spell the engine's own names once each, and have to agree.
        let stack = try String(contentsOfFile:"../Scripts/stack.zsh",encoding:.utf8).components(separatedBy:"\n")
        func spelled(_ name: String) -> String { stack.first { $0.hasPrefix(name+"=") }.map { String($0.dropFirst(name.count+1)) } ?? "" }
        let shared = spelled("old_folder"), own = spelled("own_folder")
        precondition(shared == EngineName.folderBefore && spelled("old_name") == EngineName.fileBefore && own == EngineName.folder && spelled("own_name") == EngineName.file)
        precondition(EngineName.handed(["SVX_ONE_PAD":"1","SILVEX_MODS":"m"]) == [EngineName.fileBefore.uppercased()+"_ONE_PAD":"1","SILVEX_MODS":"m"])
        func named(_ script: String) throws -> String {
            let text = try String(contentsOfFile:"../Scripts/"+script,encoding:.utf8)
            return try text.components(separatedBy:"\n").first { $0.hasPrefix("root=\"$parent/") }.map { String($0.dropFirst(14).prefix { $0 != "\"" }).replacingOccurrences(of:"$old_folder",with:shared).replacingOccurrences(of:"$own_folder",with:own) } ?? { throw Problem("No folder in "+script) }()
        }
        try Data([1]).write(to:folder.appendingPathComponent("Engine.tar.xz"))
        for name in ["engine.zsh","install.zsh"] { try Data().write(to:folder.appendingPathComponent(name)) }
        for (macOS,script) in [("15.0","engine.zsh"),("99.0","install.zsh")] {
            try write(macOS)
            let place = Installer.folder(bundle:folder,base:folder)
            precondition(place.lastPathComponent == (try! named(script)),"\(script) and the app use different folders")
            precondition((PackedEngine.usable(bundle:folder,root:place) != nil) == (script == "engine.zsh"))
        }
        // The included engine from before it was renamed is found, until the renamed one is there.
        try write("15.0")
        let homes = folder.appendingPathComponent("homes")
        for name in [EngineName.folderBefore,EngineName.folder] {
            let place = homes.appendingPathComponent("Engines/\(name)-1.3")
            try fm.createDirectory(at:place,withIntermediateDirectories:true)
            try Data().write(to:place.appendingPathComponent(".silvex-prebuilt"))
            precondition(Installer.folder(bundle:folder,base:homes).path == place.path)
        }
        // An unmarked folder in the way: the engine is built in the other one, and found there.
        try write("15.0")
        try fm.createDirectory(at:Installer.folder(bundle:folder,base:folder),withIntermediateDirectories:true)
        precondition(Installer.folder(bundle:folder,base:folder).lastPathComponent == (try! named("install.zsh")))
        let built = folder.appendingPathComponent("built"), parts = Installer.unfinished(at:built)
        precondition(parts.count == 7)
        for name in parts {
            let file = built.appendingPathComponent(name)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data().write(to:file)
        }
        precondition(Installer.unfinished(at:built).isEmpty)

        func message(_ body: String, setup: Bool = true) throws -> Problem {
            let script = folder.appendingPathComponent("run.zsh")
            try Data(body.utf8).write(to:script)
            do { try Session.run(Job(script:script,arguments:[],environment:[:]),setup:setup) { _ in } } catch let error as Problem { return error }
            throw Problem("Did not fail")
        }
        precondition(try! message("print 'cc: fatal error: missing.h not found'\nprint -u2 -P '%F{red}error:%f Homebrew could not install wget. Fix that and run ./setup.sh again'\nexit 1").message == "Homebrew could not install wget. Fix that and try again\n\nThe log says: cc: fatal error: missing.h not found")
        precondition(try! message("print 'cp: x: No space left on device'\nprint -u2 'the bridge failed to build'\nexit 1").message.hasPrefix("Your disk is full."))
        precondition(try! message("print 'curl: (6) Could not resolve host: a.b'\nexit 1").message.hasPrefix("A download failed."))
        precondition(try! message("print 'checking for error.h... no'\nprint 'cc: warning: 0 errors'\nprint -u2 'Free at least 15 GB'\nexit 1").message == "Free at least 15 GB")
        let long = "Error: The title's own DLLs are missing: A.dll, B.dll not in Z:\\Users\\someone\\Games, and neither the host nor \(EngineName.folder) provides them: the package is incomplete"
        precondition(Report.known(long) == GameFile.incomplete("A.dll, B.dll"))
        let log = Report.text("Reason",lines:["/Users/someone/Games/x.exe","Z:\\Users\\someone\\Games\\y"],game:"/Users/someone/Games/x.exe",home:"/Users/someone",user:"someone")
        precondition(log.contains("<game folder>/x.exe") && log.contains("Z:<game folder>\\y") && !log.contains("someone") && log.contains("macOS"))

        // A program that asks for the game's own files, alone in a folder.
        var exe = Data(count:4096)
        func put(_ value: Int, _ at: Int, _ size: Int = 4) { for i in 0..<size { exe[at+i] = UInt8((value >> (8*i)) & 255) } }
        exe.replaceSubrange(0..<2,with:Data("MZ".utf8)); put(64,60)
        exe.replaceSubrange(64..<70,with:Data([80,69,0,0,0x64,0x86])); put(1,70,2); put(240,84,2); put(2,86,2); put(0x20b,88,2)
        put(0x600_0000,64+80); put(0x1000,88+120)
        put(0x1000,88+240+12); put(2048,88+240+16); put(1024,88+240+20)
        put(0x1100,1024+12); put(0x1180,1024+32)
        exe.replaceSubrange(1280..<1298,with:Data("XboxBvhBuilder.dll".utf8)); exe.replaceSubrange(1408..<1420,with:Data("KERNEL32.dll".utf8))
        let alone = folder.appendingPathComponent("alone"); try fm.createDirectory(at:alone,withIntermediateDirectories:true)
        let program = alone.appendingPathComponent("game.exe"); try exe.write(to:program)
        do { _ = try GameFile.inspect(program); fatalError("An incomplete game was accepted") } catch let error as Problem { precondition(error.message == GameFile.incomplete("XboxBvhBuilder.dll")) }
        try Data().write(to:alone.appendingPathComponent("xboxbvhbuilder.DLL"))
        _ = try GameFile.inspect(program)
        print("PASS · app and setup scripts agree on the engine folder, real reasons for a failed setup, missing game files, private details")
    }
    static func packedTests() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Silvex-packed-\(UUID().uuidString)")
        defer { try? fm.removeItem(at:folder) }
        let bundle = folder.appendingPathComponent("app"), root = folder.appendingPathComponent("engine")
        try fm.createDirectory(at:bundle,withIntermediateDirectories:true)
        let hash = String(repeating:"a",count:64)
        func write(_ macOS:String) throws { try Data("version=1.2-1\nmacos=\(macOS)\nfiles=3\nsha256=\(hash)\n".utf8).write(to:bundle.appendingPathComponent("Engine.txt")) }
        func usable() -> PackedEngine? { PackedEngine.usable(bundle:bundle,root:root) }
        try write("15.0")
        precondition(usable() == nil) // no archive
        try Data([1]).write(to:bundle.appendingPathComponent("Engine.tar.xz"))
        precondition(usable()?.version == "1.2-1")
        for name in ["engine.zsh","install.zsh"] { try Data().write(to:bundle.appendingPathComponent(name)) }
        try write("99.0")
        precondition(usable() == nil)
        try write("15.0")
        // An engine built on this Mac is never replaced. A ready-built one can be repaired.
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        precondition(usable() == nil)
        try Data().write(to:root.appendingPathComponent(".silvex-prebuilt"))
        precondition(usable() != nil)
        precondition(PackedEngine("version=1\nmacos=26\nsha256=\(hash)") == nil && PackedEngine("") == nil)

        precondition(Installer.percent("SX_PERCENT 42") == 42 && Installer.percent("SX_PERCENT 101") == nil && Installer.percent("SX_PERCENT x") == nil)
        let start = Date(timeIntervalSince1970:1_000)
        let reader = SetupReader(root:root,packed:true,now:start)
        var last = -1
        for (index,item) in SetupPhase.packedSteps.enumerated() {
            precondition(Installer.stage("SX_STEP "+item.step) == item.step)
            reader.record(item.step,now:start)
            reader.record(percent:index*20,now:start)
            reader.record(percent:0,now:start) // never moves back
            let now = reader.snapshot(now:start.addingTimeInterval(5))
            precondition(now.phase == item.phase && now.title == item.step && now.overall == index*20 && now.overall! > last)
            precondition(SetupPhase.shown(packed:true).contains(now.phase) && now.percent == "\(index*20)%")
            last = now.overall!
        }
    }
    /// Only the engine inside Silvex is used. A folder from an earlier version is let go of, and its saves come along.
    @MainActor static func ownEngineTests() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("Silvex own \(UUID().uuidString)")
        defer { try? fm.removeItem(at:base) }
        let kit = base.appendingPathComponent("kit"), engine = base.appendingPathComponent("engine"), tools = engine.appendingPathComponent("tools/macos")
        for dir in [kit,tools] { try fm.createDirectory(at:dir,withIntermediateDirectories:true) }
        for name in ["engine.zsh","install.zsh","Play Silvex.command"] { try Data().write(to:kit.appendingPathComponent(name)) }
        precondition(try! Installer.job(toolkit:nil,bundle:kit).environment.isEmpty)
        let dmg = kit.appendingPathComponent("a.dmg")
        precondition(try! Installer.job(toolkit:dmg,bundle:kit).environment == ["GPTK_DMG":dmg.path])
        precondition(Store.isOwn(engine.path) && !Store.isOwn(Installer.root.path) && !Store.isOwn(Installer.previous.path))
        try Data().write(to:engine.appendingPathComponent(".silvex-root"))
        let runner = tools.appendingPathComponent("repro-native.sh")
        try Data().write(to:runner); try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:runner.path)
        var library = Library()
        library.engine = engine.path
        precondition(try! Job.make(library,check:true,bundle:kit).environment["SILVEX_OLD_ENGINE"] == nil)
        library.oldEngine = "/Volumes/Games/My Folder"
        precondition(try! Job.make(library,check:true,bundle:kit).environment["SILVEX_OLD_ENGINE"] == "/Volumes/Games/My Folder")
        let reopened = try JSONDecoder().decode(Library.self,from:JSONEncoder().encode(library))
        precondition(reopened.oldEngine == library.oldEngine && reopened.engine == library.engine)
        // The engine's messages are shown without its internal name. Paths are not touched.
        precondition(Library.plain("\(EngineName.folderBefore): panic on thread 3") == "Engine: panic on thread 3")
        precondition(Library.plain("Update \(EngineName.folderBefore) in Setup") == "Update Engine in Setup")
        precondition(Library.plain("/a/Engines/\(EngineName.folderBefore)-1.3/x") == "/a/Engines/\(EngineName.folderBefore)-1.3/x")
        // Nothing the player can read has it either: not in any language, and not in the app's own texts.
        let name = "Win" + "Mac"
        let phrases = try String(contentsOf:URL(fileURLWithPath:"Assets/Languages.txt"),encoding:.utf8)
        precondition(!phrases.contains(name))
        let sources = try fm.subpathsOfDirectory(atPath:"Source").filter { $0.hasSuffix(".swift") }
        precondition(sources.count > 40)
        for file in sources {
            for line in try String(contentsOfFile:"Source/"+file,encoding:.utf8).components(separatedBy:"\n") where line.lowercased().contains(name.lowercased()) || line.contains("EngineName.folder") {
                let spelled = file == "Play/Core.swift" && line.hasPrefix("    static let f")
                let internalUse = !line.lowercased().contains(name.lowercased()) && ["Engines/\\(","building \\(","replacingOccurrences"].contains { line.contains($0) }
                precondition(spelled || internalUse,"\(file): \(line)")
            }
        }
        print("PASS · only the included engine, saves of an earlier folder kept, its name shown nowhere")
        var input = InputSettings()
        precondition(input.environment["SVX_PROMPTS"] == "auto")
        input.prompts = "playstation"
        precondition(input.environment["SVX_PROMPTS"] == "playstation")
        input.prompts = "other"
        precondition(input.environment["SVX_PROMPTS"] == "auto")
        input.enabled = false
        precondition(input.environment["SVX_PROMPTS"] == "keyboard")
        let old = try JSONDecoder().decode(InputSettings.self,from:Data(#"{"keys":"WASDFGHQEUOVRCPIJKLBXY","buttons":"ABXYLR","enabled":true,"unified":false,"rumble":false,"zone":15,"gain":100,"sound":false}"#.utf8))
        precondition(old.picture == "auto")
        precondition(old.environment["SVX_PAD_BACKGROUND"] == "1")
        precondition(old.environment["SVX_DISABLE_HIDAPI"] == "0")
        precondition(old.environment["SVX_NINTENDO_BUTTON_LABELS"] == "0")
        precondition(old.environment["SVX_HIDE_DUPLICATE_XINPUT"] == "0")
        precondition(old.environment["SVX_SDL_REPORT_MS"] == "4")
        precondition(old.environment["SVX_NGX_SIGNER"] == nil && old.environment["SVX_HIDE_WINE_EXPORTS"] == nil)
        var tuned = old
        tuned.compatMode = true; tuned.backgroundInput = false; tuned.nintendoLabels = true
        tuned.hideDuplicateXInput = true; tuned.sdlReportMs = 99; tuned.ngxSigner = false; tuned.hideWineExports = false
        precondition(tuned.environment["SVX_DISABLE_HIDAPI"] == "1")
        precondition(tuned.environment["SVX_PAD_BACKGROUND"] == "0")
        precondition(tuned.environment["SVX_NINTENDO_BUTTON_LABELS"] == "1")
        precondition(tuned.environment["SVX_HIDE_DUPLICATE_XINPUT"] == "1")
        precondition(tuned.environment["SVX_SDL_REPORT_MS"] == "16")
        precondition(tuned.environment["SVX_NGX_SIGNER"] == "0" && tuned.environment["SVX_HIDE_WINE_EXPORTS"] == "0")
        precondition(DetectedPad.classify(vendor:0x28DE,product:0x1304,name:"Steam Controller Puck",usbXInput:false) == .steamPuck)
        precondition(DetectedPad.classify(vendor:0x28DE,product:0x1303,name:"Steam Controller",usbXInput:false) == .steamController)
        precondition(DetectedPad.classify(vendor:0x045E,product:0x0B22,name:"Xbox Elite 2",usbXInput:false) == .xbox)
        precondition(DetectedPad.classify(vendor:0x054C,product:0x0CE6,name:"DualSense",usbXInput:false) == .playStation)
        precondition(DetectedPad.classify(vendor:0x057E,product:0x2009,name:"Pro Controller",usbXInput:false) == .nintendo)
        precondition(DetectedPad.classify(vendor:0x045E,product:0x028E,name:"Controller",usbXInput:true) == .xboxUSBXInput)
        precondition(DetectedPad.isUSBXInput(interfaceClass:0xFF,subclass:0x5D,protocol:0x01))
        precondition(DetectedPad.isUSBXInput(interfaceClass:0xFF,subclass:0x47,protocol:0xD0))
        precondition(!DetectedPad.isUSBXInput(interfaceClass:0x03,subclass:0x00,protocol:0x00))
        print("PASS · button pictures follow the controller, settings of earlier versions open")
        let phrased = Phrases(try String(contentsOf:URL(fileURLWithPath:"Assets/Languages.txt"),encoding:.utf8))
        for layout in KeyLayout.allCases { precondition(layout.letters.sorted() == Array(KeyLayout.us),"\(layout)") }
        precondition(old.layout == nil && old.environment["SILVEX_LAYOUT"]?.count == 26)
        precondition(KeyLayout.shown("W A S D",on:KeyLayout.azerty.letters) == "Z Q S D" && KeyLayout.shown("Ctrl, Q",on:KeyLayout.azerty.letters) == "Ctrl, A" && KeyLayout.shown("N, Z",on:KeyLayout.qwertz.letters) == "N, Y")
        // The Mac's own layouts, read the way Automatic reads the one in use.
        let known:[(String,String)] = [("US",KeyLayout.us),("French",KeyLayout.azerty.letters),("German",KeyLayout.qwertz.letters),("Colemak",KeyLayout.colemak.letters),("Russian",KeyLayout.us),("Dvorak",KeyLayout.us)]
        let every = TISCreateInputSourceList(nil,true).takeRetainedValue() as! [TISInputSource]
        for (name,letters) in known {
            guard let source = every.first(where:{ TISGetInputSourceProperty($0,kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } == "com.apple.keylayout." + name }),
                  let raw = TISGetInputSourceProperty(source,kTISPropertyUnicodeKeyLayoutData) else { preconditionFailure("No layout \(name)") }
            let read = KeyLayout.letters(in:Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data)
            precondition(read == letters,"\(name): \(read)")
        }
        // The player's own keys: the file the game writes too, a taken key swaps, a layout moves only what is left.
        let us = KeyLayout.us, azerty = KeyLayout.azerty.letters
        var own = OwnKeys.set("move_up",to:"T",in:[:],on:us)
        precondition(own == ["move_up":"T"])
        own = OwnKeys.set("cover",to:"E",in:own,on:us)
        precondition(own["cover"] == "E, MOUSE5" && own["interact"] == "Q" && own["radio_wheel"] == nil)
        precondition(OwnKeys.set("interact",to:"E",in:own,on:us) == ["move_up":"T"],"Swapped back, both are the usual ones")
        precondition(OwnKeys.set("horn",to:"SPACE",in:[:],on:us) == ["horn":"SPACE","handbrake":"N"],"Jump keeps the space bar")
        precondition(OwnKeys.set("sprint",to:"K",in:[:],on:us)["right_stick_down"] == "SPACE" && OwnKeys.set("shoot_key",to:"L",in:[:],on:us)["shoot_key"] == "L, MOUSE1")
        precondition(OwnKeys.set("move_up",to:"Z",in:[:],on:azerty).isEmpty && OwnKeys.set("move_up",to:"W",in:[:],on:azerty)["move_up"] == "W")
        let kept = "; Silvex controls\n; move_up = W\nsensitivity = 1.5\n; Silvex buttons\npad_a = B\n; Silvex buttons end\n"
        let file = kept + "horn = Y\n; Silvex layout \(azerty)\nmove_left = Q\nmove_up = R\n; Silvex layout end\n"
        precondition(OwnKeys.read(file) == ["horn":"Y","move_up":"R"],"Set in the game, also inside Silvex's part")
        precondition(OwnKeys.write([:],into:file) == kept && OwnKeys.read(OwnKeys.write(own,into:file)) == own && OwnKeys.read("melee = none\r\nwalk = none\r\n") == ["walk":"none"])
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("silvex-keys-\(UUID().uuidString)/controls.ini")
        try OwnKeys.save([:],to:place); precondition(!FileManager.default.fileExists(atPath:place.path))
        try OwnKeys.save(own,to:place); precondition(OwnKeys.load(place) == own); try FileManager.default.removeItem(at:place.deletingLastPathComponent())
        precondition(OwnKeys.key(code:12,characters:"a") == "A" && OwnKeys.key(code:13,characters:"ц") == "W" && OwnKeys.key(code:18,characters:"1") == nil && OwnKeys.key(code:46,characters:",") == nil && OwnKeys.key(code:56,characters:nil) == "SHIFT")
        for action in OwnKeys.actions where OwnKeys.shown.contains(action.group) { precondition(phrased.translate(action.title,to:.korean) != nil,action.title) }
        // The usual keys are the engine's.
        if let folder = ProcessInfo.processInfo.environment["ENGINE_SOURCE"] {
            let rows = try String(contentsOfFile:folder + "/crates/silvex-hle/src/modules/controls-defaults.txt",encoding:.utf8).components(separatedBy:"\n").filter { $0.contains(" = ") && !$0.hasPrefix("pad_") && !$0.hasPrefix(";") }
            precondition(Set(rows) == Set(OwnKeys.actions.map { "\($0.id) = \($0.usual)" }))
        }
        print("PASS · own keys: set, swapped, kept beside the game's file")
        print("PASS · keys keep their place on AZERTY, QWERTZ and Colemak, read from the Mac's own layouts")
    }
    static func languageTests() throws {
        let text = try String(contentsOf:URL(fileURLWithPath:"Assets/Languages.txt"),encoding:.utf8)
        var seen = Set<String>()
        for block in text.components(separatedBy:"\n\n") {
            let lines = block.split(separator:"\n").filter { !$0.hasPrefix("#") }.map(String.init)
            if lines.isEmpty { continue }
            precondition(lines.count == Language.allCases.count,"\(Language.allCases.count) lines each: \(lines[0])")
            precondition(seen.insert(lines[0]).inserted,"Twice: \(lines[0])")
            for line in lines { precondition(Phrases.found(in:line).sorted() == Phrases.found(in:lines[0]).sorted(),"Marks differ: \(line)") }
        }
        let phrases = Phrases(text)
        func say(_ text:String,_ language:Language) -> String? { phrases.translate(text,to:language) }
        for page in Page.allCases { for language in Language.allCases { precondition(say(page.rawValue,language) != nil) } }
        for preset in Preset.visible { precondition(say(preset.hint + " Press \(preset.position).",.chinese)?.contains("按 \(preset.position)") == true) }
        for step in SetupPhase.packedSteps { precondition(say(step.step,.hindi) != nil && say(step.phase.note(packed:true),.russian) != nil) }
        precondition(say("Compiling shaders · 40% · 12 left",.chinese) == "正在编译着色器 · 40% · 剩余 12")
        precondition(say("Remove Water from Silvex?",.french) == "Retirer Water de Silvex ?")
        precondition(say("1 h 5 min",.russian) == "1 ч 5 мин")
        precondition(say("1 h 5 min",.japanese) == "1 時間 5 分" && say("1 h 5 min",.korean) == "1시간 5분" && say("Step 2 of 4",.spanish) == "Paso 2 de 4")
        // A text left in English would say it is translated when it is not.
        for language in [Language.japanese,.korean] {
            let left = phrases.exact.values.filter { $0[0].count > 12 && $0[language.index] == $0[0] }.map { $0[0] }
            precondition(left.isEmpty,"\(language): \(left)")
        }
        // The options added in 2.2, as the Graphics page shows them.
        for text in ["Ray tracing","Hardware ray tracing","Sharp ray tracing","Use These","Motion blur","Darker while aiming"] {
            for language in Language.allCases { precondition(say(text,language) != nil,"\(text): \(language)") }
        }
        // Suspend and resume, as the Play page shows them.
        for text in ["Suspend","Resume","Suspended · 12 min · Resume to go on from this frame","For 1 h 5 min. The game holds this frame.","For less than a minute. The game holds this frame.",
                     Suspend.dockNote,Suspend.warning("Install macOS updates") ?? "","The game could not be suspended"] {
            for language in Language.allCases { precondition(say(text,language) != nil,"\(text): \(language)") }
        }
        precondition(say("For 12 min. The game holds this frame.",.french) == "Depuis 12 min. Le jeu garde cette image.")
        precondition(say("Something new",.arabic) == nil)
        precondition(say("864 × 480 to 1080p, 2x frames",.arabic)?.contains("\u{2066}864 × 480\u{2069}") == true)
        precondition(Language.current == .english && tr("Play") == "Play")
        print("PASS · nine languages, every text complete, names and numbers kept")
    }
    @MainActor static func activityTests() throws {
        var game = Game(name:"One",path:"a.exe")
        var first = PlayLog(); first.seconds = 600; first.date = Date(timeIntervalSince1970:1_000_000)
        game.lastPlay = first; game.playTime = 600
        var next = PlayLog(); next.seconds = 120; next.set = "Steady 40"; next.date = Date(timeIntervalSince1970:1_000_000+86_400)
        game.keep(next)
        precondition(game.history == [next,first] && game.lastPlay == next && game.playTime == 720,"The session from before the list is kept")
        for _ in 0..<250 { game.keep(next) }
        precondition(game.history?.count == 200)
        let old = try JSONDecoder().decode(PlayLog.self,from:Data(#"{"date":0,"seconds":60,"rendered":10,"shown":40}"#.utf8))
        precondition(old.set == nil && old.shown == 40)
        var calendar = Calendar(identifier:.gregorian); calendar.timeZone = TimeZone(identifier:"UTC")!
        let days = PlayLog.days([next,first],count:3,now:next.date,calendar:calendar)
        precondition(days.map(\.seconds) == [0,600,120])
        precondition(Check.game(chosen:false,found:false).level == .bad && Check.game(chosen:true,found:false).fix == "Locate…" && Check.game(chosen:true,found:true).level == .good)
        precondition(Check.engine(missing:true,newer:true).level == .bad && Check.engine(missing:false,newer:true).fix == "Update")
        precondition(Check.memory(free:10).level == .note && Check.memory(free:60).level == .good && Check.memory(free:nil).level == .good)
        precondition(Check.space(free:4_000_000_000).fix != nil && Check.space(free:90_000_000_000).fix == nil)
        precondition(Findable.rank("ful",title:"Full screen",words:"window") == 0 && Findable.rank("window",title:"Full screen",words:"window") == 2 && Findable.rank("zebra",title:"Full screen",words:"window") == nil)
        precondition(Findable.rank("netteté",title:"Nettete",words:"") == 0)
        let store = Store(preview:true)
        precondition(Set(store.findable.map(\.id)).count == store.findable.count,"No entry twice")
        precondition(store.find("fps").count > 1 && store.find("full").first?.title == "Full screen" && store.find("qqqq").isEmpty)
        store.busy = "Playing"
        precondition(store.find("play").first?.enabled == false && store.find("hide").first?.enabled == true)
        let phrases = Phrases(try String(contentsOf:URL(fileURLWithPath:"Assets/Languages.txt"),encoding:.utf8))
        for item in store.findable where !Preset.all.contains(where:{ $0.name == item.title }) {
            precondition(phrases.translate(item.title,to:.chinese) != nil && phrases.translate(item.place,to:.chinese) != nil,item.title)
        }
        func at(_ seconds:Double) -> Date { Date(timeIntervalSince1970:seconds) }
        var side = ControlsSide()
        side.open(0); side.see(0,at:at(9))
        precondition(!side.controller,"Without a controller the keyboard is there at once and stays")
        side.see(1,at:at(10))
        precondition(side.controller,"One that is found later brings its side up")
        side.pick(false); side.see(1,at:at(40))
        precondition(!side.controller,"The player's choice stays")
        side.see(2,at:at(41))
        precondition(side.controller)
        side.see(0,at:at(50)); side.see(0,at:at(50.9)); side.see(1,at:at(50.95)); side.see(0,at:at(60)); side.see(0,at:at(60.9))
        precondition(side.controller,"A short dropout changes nothing")
        side.see(0,at:at(61))
        precondition(!side.controller,"Back to the keyboard when it is gone")
        side.pick(true); side.see(0,at:at(80))
        precondition(side.controller,"The controller side can be opened without one")
        side.open(1)
        precondition(side.controller,"A connected controller shows at once")
        let starting = Store(preview:true)
        precondition(!starting.logOpen,"The ready check comes first")
        starting.page = .graphics; starting.searching = true
        starting.followLog()
        precondition(starting.logOpen && starting.page == .play && !starting.searching)
        print("PASS · play history of old and new libraries, ready check, search, side of the Controls page")
    }
    @MainActor static func guideTests() throws {
        var library = Library()
        precondition(Store.wantsGuide(library,seen:false,step:nil) && !Store.wantsGuide(library,seen:true,step:nil))
        library.games = [Game(name:"One",path:"a.exe")]
        precondition(!Store.wantsGuide(library,seen:false,step:nil),"Never for someone who already has a game")
        precondition(Store.wantsGuide(library,seen:false,step:3),"It goes on where it was when Silvex was closed")
        precondition(!Store.wantsGuide(library,seen:true,step:3))
        let store = Store(preview:true)
        precondition(store.guide == nil)
        store.openGuide(); precondition(store.guide == 0)
        store.showGuide(9); precondition(store.guide == 4)
        store.closeGuide(); precondition(store.guide == nil)
        store.busy = "Working"; store.openGuide(); precondition(store.guide == nil)
        print("PASS · the first setup shows once, and only to someone new")
    }
    static func earlierTests(_ root: URL) throws {
        typealias Copy = Earlier.Copy
        let one = Copy(build:16,folder:100), again = Copy(build:16,folder:200), newer = Copy(build:28,folder:300)
        precondition(!Earlier.asks(last:nil,now:one,found:false),"Nothing found, nothing to ask")
        precondition(Earlier.asks(last:nil,now:one,found:true))
        precondition(!Earlier.asks(last:one,now:one,found:true),"The same copy asks once")
        precondition(Earlier.asks(last:one,now:again,found:true),"Installed again")
        precondition(!Earlier.asks(last:one,now:newer,found:true),"An update keeps everything without a question")
        precondition(Earlier.asks(last:newer,now:one,found:true),"Back to an older version")
        precondition(Copy(one.text) == one && Copy("16") == nil && Copy(nil) == nil)
        let fm = FileManager.default, dir = root.appendingPathComponent("Earlier"), trash = root.appendingPathComponent("Earlier Trash")
        try fm.createDirectory(at:trash,withIntermediateDirectories:true)
        var found = Earlier.find(in:dir); precondition(found.isEmpty)
        for name in ["Library.json","Last scene.jpg","MetalCache/a/b.bin","Saves/one/saves/game.sav","Backups/one/game.sav","Engines/\(EngineName.folder)-1.3/.silvex-ready","Logs/last.txt"] {
            let file = dir.appendingPathComponent(name)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data("x".utf8).write(to:file)
        }
        found = Earlier.find(in:dir); precondition(found == Earlier.allCases)
        try Earlier.startFresh(in:dir) { try fm.moveItem(at:$0,to:trash.appendingPathComponent($0.lastPathComponent)) }
        found = Earlier.find(in:dir); precondition(found == [.saves,.engine])
        for name in ["Saves/one/saves/game.sav","Backups/one/game.sav","Engines/\(EngineName.folder)-1.3/.silvex-ready","Logs/last.txt"] {
            precondition(fm.fileExists(atPath:dir.appendingPathComponent(name).path),"\(name) must stay")
        }
        let moved = try fm.contentsOfDirectory(atPath:trash.path).sorted(); precondition(moved == ["Last scene.jpg","Library.json","MetalCache"])
        print("PASS · a reinstall asks once, and starting fresh never touches saves, backups or the engine")
    }
    static func spaceTests(_ base: URL) throws {
        let fm = FileManager.default, root = base.resolvingSymlinksInPath().appendingPathComponent("Space"), now = Date()
        func put(_ path: String,_ age: Double = 0) throws {
            let file = root.appendingPathComponent(path)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(repeating:7,count:9000).write(to:file)
            try fm.setAttributes([.modificationDate:now.addingTimeInterval(-age)],ofItemAtPath:file.path)
        }
        func there(_ path: String) -> Bool { fm.fileExists(atPath:root.appendingPathComponent(path).path) }
        precondition(SpaceSaver.scan(root).isEmpty)
        let safe = ["MetalCache/metal-cache-m4-v2-f1010-c0123456789abcdef-h1/pipelines.metallib","MetalCache/something else/a.bin","Saves/7952987A/one","Engines/\(EngineName.folder)-1.3/a","Library.json","Last scene.jpg"]
        for path in safe { try put(path) }
        try put("MetalCache/metal-cache-v2-f1010-c0123456789abcdef/pipelines.metallib",600) // Used together with the newest.
        precondition(SpaceSaver.scan(root).isEmpty,"Nothing in use is offered")
        try put("MetalCache/metal-cache-v1-f1010/pipelines.metallib",90000)
        try put("Logs/one.txt"); try put("Logs/two.txt"); try put("Logs/keep.json")
        for n in 1...5 { try put("Backups/Autosaves/A/Silvex 2026-12-0\(n)T00-00-00Z AAAAA/save") }
        try put("Backups/Autosaves/B/Silvex 2026-12-01T00-00-00Z AAAAA/save")
        try put("Backups/Before/save")
        // A link is never followed and never offered.
        let outside = base.appendingPathComponent("Outside"); try fm.createDirectory(at:outside,withIntermediateDirectories:true)
        try Data(repeating:1,count:9000).write(to:outside.appendingPathComponent("mine.txt"))
        try fm.createSymbolicLink(at:root.appendingPathComponent("Backups/Linked"),withDestinationURL:outside)
        try fm.createSymbolicLink(at:root.appendingPathComponent("MetalCache/metal-cache-v1-f1009"),withDestinationURL:outside)
        let found = SpaceSaver.scan(root)
        precondition(found.map(\.id) == ["shaders","logs","autosaves","backup/Before"],"\(found.map(\.id))")
        precondition(found[0].files.map(\.lastPathComponent) == ["metal-cache-v1-f1010"] && found[1].files.count == 2 && found[2].files.count == 2 && found.allSatisfy { $0.bytes >= 9000 })
        precondition(found.map(\.trash) == [false,false,true,true])
        // Only what was chosen goes, and backups only to the Trash.
        var trashed = [String]()
        let first = SpaceSaver.clear([found[0]],in:root,trash:{ _ in preconditionFailure("Shaders are not backups") })
        precondition(first.gone >= 9000 && first.failed.isEmpty && !there("MetalCache/metal-cache-v1-f1010") && there("Logs/one.txt") && there("Backups/Before/save"))
        let second = SpaceSaver.clear([found[2]],in:root,trash:{ trashed.append($0.lastPathComponent) })
        precondition(second.failed.isEmpty && trashed.count == 2 && trashed.allSatisfy { $0.contains("-01T") || $0.contains("-02T") } && there("Backups/Autosaves/A/Silvex 2026-12-01T00-00-00Z AAAAA/save"))
        // A backup that cannot go to the Trash stays, and the player is told.
        let third = SpaceSaver.clear([found[3]],in:root,trash:{ _ in throw Problem("No Trash") })
        precondition(third.gone == 0 && third.failed == ["Before"] && there("Backups/Before/save"))
        // Something that is not on the list any more is left alone, whatever was asked.
        let forged = SpaceItem(id:"logs",title:"Logs",detail:"",files:[root.appendingPathComponent("Saves")],bytes:1,trash:false)
        precondition(SpaceSaver.clear([forged,found[0]],in:root).gone == 0)
        _ = SpaceSaver.clear([found[1]],in:root)
        precondition(!there("Logs/one.txt") && there("Logs/keep.json") && safe.allSatisfy(there) && fm.fileExists(atPath:outside.appendingPathComponent("mine.txt").path))
        print("PASS · freeing space: only what is ticked, never saves, links or anything in use")
    }
    static func uninstallTests(_ base: URL) throws {
        let fm = FileManager.default, home = base.resolvingSymlinksInPath().appendingPathComponent("Leaving"), id = "io.github.zidhuship.Silvex"
        let support = home.appendingPathComponent("Library/Application Support/Silvex"), library = home.appendingPathComponent("Library"), app = home.appendingPathComponent("Applications/Silvex.app")
        let trash = home.appendingPathComponent("Trash"), game = home.appendingPathComponent("Games/game.exe")
        func put(_ url: URL) throws { try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true); try Data([1]).write(to:url) }
        func there(_ path: String) -> Bool { fm.fileExists(atPath:home.appendingPathComponent(path).path) }
        func toTrash(_ url: URL) throws { try fm.createDirectory(at:trash,withIntermediateDirectories:true); try fm.moveItem(at:url,to:trash.appendingPathComponent(UUID().uuidString + " " + url.lastPathComponent)) }
        func fill() throws {
            for path in ["Saves/A/one","Save files/a.svx","Backups/b","Engines/x/y","MetalCache/z","Mods/On/m","Logs/l.txt","Library.json",".hidden"] { try put(support.appendingPathComponent(path)) }
            try put(app.appendingPathComponent("Contents/MacOS/Silvex")); try put(library.appendingPathComponent("Caches/\(id)/c")); try put(library.appendingPathComponent("Caches/Another app/c"))
        }
        func items(_ keep: Bool) -> [URL] { Uninstall.items(app:app,support:support,library:library,id:id,keepSaves:keep) }
        try fill(); try put(game)
        // The link that setup makes goes. What it points to does not.
        try fm.createDirectory(at:library.appendingPathComponent("Caches/silvex-wine-12"),withIntermediateDirectories:true)
        try fm.createSymbolicLink(at:library.appendingPathComponent("Caches/silvex-wine-12/target"),withDestinationURL:game.deletingLastPathComponent())
        precondition(items(true).last == app)
        // Something that cannot go leaves the app there, and says what is left.
        let stuck = Uninstall.run([support.appendingPathComponent("Logs"),app],trash:{ _ in throw Problem("No Trash") })
        precondition(stuck.map(\.lastPathComponent) == ["Logs","Silvex.app"] && there("Applications/Silvex.app"))
        precondition(Uninstall.run(items(true),trash:toTrash).isEmpty)
        let stayed = try fm.contentsOfDirectory(atPath:support.path).sorted()
        precondition(stayed == ["Backups","Save files","Saves"] && there("Library/Application Support/Silvex/Saves/A/one"))
        precondition(!there("Applications/Silvex.app") && !there("Library/Caches/\(id)") && !there("Library/Caches/silvex-wine-12") && there("Library/Caches/Another app/c") && there("Games/game.exe"))
        try fill()
        precondition(Uninstall.run(items(false),trash:toTrash).isEmpty && !there("Library/Application Support/Silvex") && !there("Applications/Silvex.app") && there("Games/game.exe"))
        precondition(items(false).isEmpty,"Nothing is left")
        // Cleaning shaders takes the shaders and the marks, and nothing beside them.
        let cache = home.appendingPathComponent("MetalCache"), one = "metal-cache-m4-v2-f1010-c0123456789abcdef-h1"
        for path in ["\(one)/pipelines.metallib",".every-shader-1.3-33","mine/keep"] { try put(cache.appendingPathComponent(path)) }
        try fm.createSymbolicLink(at:cache.appendingPathComponent("metal-cache-v1-f1010"),withDestinationURL:game.deletingLastPathComponent())
        try ShaderCache.clear(cache)
        let rest = try fm.contentsOfDirectory(atPath:cache.path).sorted()
        precondition(rest == ["metal-cache-v1-f1010","mine"] && there("Games/game.exe"))
        try ShaderCache.clear(home.appendingPathComponent("No such folder"))
        print("PASS · uninstall: all of Silvex, only to the Trash, saves kept unless told otherwise, never the game")
    }
    static func logTests(_ root: URL) throws {
        let folder = root.appendingPathComponent("Logs")
        // A fixed zone, so that the times below are the same on every Mac.
        let log = SessionLog(folder:folder,zone:TimeZone(secondsFromGMT:-3*3600)!)
        precondition(log.isEmpty && log.report().isEmpty && log.short().isEmpty && log.recent().isEmpty)
        func begin() { log.begin("Game",facts:["Silvex 2.1","Owner Test Person"],game:"/Users/tester/Downloads/G"+"TA.6.Copy/My Game/secret_title.exe",home:"/Users/tester",user:"tester",person:"Test Person") }
        begin()
        log.add("\u{1B}[2m2026-12-23T22:15:18.948397Z\u{1B}[0m \u{1B}[32m INFO\u{1B}[0m \u{1B}[2m\(EngineName.file)_gpu::metal\u{1B}[0m opened Z:\\Users\\tester\\Downloads\\G"+"TA.6.Copy\\My Game\\data.rpf")
        log.add(#"file "Z:\\Users\\tester\\Downloads\\G"#+#"TA.6.Copy\\My Game\\secret_title.exe" and /Users/tester/Library/x by tester, secret_title, SVX_GPU=1"#)
        log.add("host prod.rock"+"stargames.com, Gra"+"nd The"+"ft Auto VI, G"+"TA VI, g"+"ta6, mail a.b@example.com, C:\\users\\tester\\x")
        for n in 0..<5000 { log.add("2026-12-23T22:15:19.000000Z  WARN \(EngineName.file)_gpu::pager: buffer \(n) of \(n*3) MiB"); log.add("pace32 display frame=\(n)"); log.add("FPS_SAMPLE t=\(n)") }
        for n in 0..<9000 { log.add("2026-12-23T22:15:20.000000Z  INFO message \(String(UnicodeScalar(UInt8(97 + n % 26))))\(String(UnicodeScalar(UInt8(97 + n / 26 % 26)))) \(String(repeating:"é",count:600))") }
        for _ in 0..<130 { for _ in 0..<60 { log.add(Sample(real:8,total:48,duration:1,gap:200),note:"hot, GPU 60 %") } }
        log.add("win"+"mac_metal: frame generation makes no frame: no drawable for a made frame")
        log.add("engine: unhandled exception 0x80000003")
        let live = log.report()
        precondition(live.contains("still running") && live.contains("19:15:18  INFO silvex_gpu::metal opened <game folder>\\data.rpf"),live)
        log.finish("Failed: The game stopped at /Users/tester/x")
        log.add("too late")
        log.flush()
        let text = log.report()
        for word in ["tester","Test Person","secret_title","rock"+"star","The"+"ft","G"+"TA","g"+"ta6","example.com","win"+"mac","WIN"+"MAC","pace32","FPS_SAMPLE","\u{1B}","too late"] {
            precondition(!text.lowercased().contains(word.lowercased()),word)
        }
        precondition(text.contains("5000x 19:15:19  WARN") && text.contains("Failed: The game stopped at ~/x after") && text.contains("unhandled exception 0x80000003"))
        precondition(text.contains("  8.0 rendered   48.0 shown  longest gap  200 ms  hot, GPU 60 %") && text.contains("(40 after the tenth left out)"))
        precondition(text.contains("\n\nChanges\n") && text.contains(" s  silvex_metal: frame generation makes no frame"))
        precondition(text.utf8.count <= SessionLog.limit)
        let short = log.short()
        precondition(short.utf16.count <= SessionLog.message && short.hasPrefix("Game, ") && short.contains("Result: Failed") && short.hasSuffix(String(text.suffix(200))),short)
        // The next start of Silvex still has it, and only ten stay.
        precondition(SessionLog(folder:folder).report() == text && SessionLog(folder:folder).recent().last != nil)
        for n in 10..<30 { try Data("old".utf8).write(to:folder.appendingPathComponent("2020-01-\(n).txt")) }
        log.save(); log.flush()
        let kept = try FileManager.default.contentsOfDirectory(atPath:folder.path)
        precondition(kept.count == 10)
        // The engine writes UTC, the log has the time of the header, also past midnight and when summer time changes.
        func time(_ stamp: String,_ zone: String) -> String { SessionLog.bare(stamp + " WARN x",zone:TimeZone(identifier:zone)!) }
        for (stamp,zone,local) in [("2026-12-30T02:51:12.000000Z","America/Sao_Paulo","23:51:12"),("2026-12-30T03:00:00.000000Z","America/Sao_Paulo","00:00:00"),
                                   ("2026-12-29T23:30:05.000000Z","Asia/Kolkata","05:00:05"),
                                   ("2026-03-08T06:59:59.000000Z","America/New_York","01:59:59"),("2026-03-08T07:00:00.000000Z","America/New_York","03:00:00")] {
            precondition(time(stamp,zone) == local + " WARN x",time(stamp,zone))
        }
        precondition(time("2026-12-30Txx:51:12.000000Z","UTC") == "2026-12-30Txx:51:12.000000Z WARN x")
        // A real session, when there is one to try it on.
        if let path = ProcessInfo.processInfo.environment["SILVEX_TEST_LOG"], let exe = ProcessInfo.processInfo.environment["SILVEX_TEST_EXE"] {
            let real = SessionLog(folder:root.appendingPathComponent("Real logs"))
            real.begin("Game",facts:[],game:exe)
            let lines = String(decoding:try Data(contentsOf:URL(fileURLWithPath:path)),as:UTF8.self).components(separatedBy:"\n"), clock = Date()
            for line in lines { real.add(line); if let sample = Sample.read(line) { real.add(sample,note:"") } }
            print("\(lines.count) lines in \(Date().timeIntervalSince(clock)) s, report \(real.report().utf8.count) bytes")
            try Data(real.short().utf8).write(to:URL(fileURLWithPath:path + ".report"))
        }
        print("PASS · the log is short, private and kept")
    }
    static func pcProgramTests(_ root: URL) throws {
        // A large x64 program with an import table, as a real one has it.
        func program(_ libraries: [String]) -> Data {
            var data = Data(count:0x1000)
            func put(_ at: Int,_ value: Int,_ size: Int = 4) { for i in 0..<size { data[at+i] = UInt8((value >> (8*i)) & 255) } }
            func put(_ at: Int,_ text: String) { data.replaceSubrange(at..<at+text.utf8.count,with:Data(text.utf8)) }
            put(0,"MZ"); put(60,0x80); put(0x80,"PE"); put(0x84,0x8664,2); put(0x86,1,2); put(0x94,240,2); put(0x96,0x22,2)
            put(0x98,0x20b,2); put(0x98+56,0x600_0000); put(0x98+120,0x2000)
            let section = 0x98 + 240
            put(section+8,0xC00); put(section+12,0x2000); put(section+16,0xC00); put(section+20,0x400)
            for (i,name) in libraries.enumerated() { put(0x400+i*20+12,0x2400+i*40); put(0x800+i*40,name) }
            return data
        }
        let folder = root.appendingPathComponent("PC program"), exe = folder.appendingPathComponent("Big.exe")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        for good in [["KERNEL32.dll","d3d12_xs.dll"],["d3d12_x.dll","USER32.dll"],[]] { try program(good).write(to:exe); _ = try GameFile.inspect(exe) }
        for bad in [["KERNEL32.dll","D3D12.dll"],["user32.dll"],["GDI32.dll","WINTRUST.dll"]] {
            try program(bad).write(to:exe)
            do { _ = try GameFile.inspect(exe); fatalError("A PC program was accepted") } catch { precondition(error.localizedDescription.contains("program for Windows PCs")) }
        }
        // Picked by mistake, it still leads to the game beside it.
        let game = folder.appendingPathComponent("Game"), main = game.appendingPathComponent("main.exe")
        try FileManager.default.createDirectory(at:game,withIntermediateDirectories:true)
        try program(["d3d12_xs.dll"]).write(to:main)
        let found = try GameFile.choose(exe)
        precondition(found.url.lastPathComponent == "main.exe")
        // General 32-bit (i386 PE32) and 64-bit (x86_64 PE32+) executables are accepted by inspectWindowsPE, while DLLs/invalid headers are rejected.
        func makePE(machine: Int, magic: Int, characteristics: Int) -> Data {
            var data = Data(count:0x200)
            func put(_ at: Int,_ value: Int,_ size: Int = 4) { for i in 0..<size { data[at+i] = UInt8((value >> (8*i)) & 255) } }
            data[0] = 77; data[1] = 90; put(60,0x80)
            data[0x80] = 80; data[0x81] = 69
            put(0x84,machine,2); put(0x96,characteristics,2); put(0x98,magic,2)
            return data
        }
        let pe32 = folder.appendingPathComponent("App32.exe"), pe64 = folder.appendingPathComponent("App64.exe")
        let badDLL = folder.appendingPathComponent("Lib.exe"), badArm = folder.appendingPathComponent("Arm.exe")
        try makePE(machine:0x014c,magic:0x010b,characteristics:0x0102).write(to:pe32)
        try makePE(machine:0x8664,magic:0x020b,characteristics:0x0022).write(to:pe64)
        try makePE(machine:0x8664,magic:0x020b,characteristics:0x2022).write(to:badDLL)
        try makePE(machine:0xaa64,magic:0x020b,characteristics:0x0022).write(to:badArm)
        let r32 = try GameFile.inspectWindowsPE(pe32), r64 = try GameFile.inspectWindowsPE(pe64)
        precondition(!r32.is64Bit && r32.machine == 0x014c)
        precondition(r64.is64Bit && r64.machine == 0x8664)
        for bad in [badDLL, badArm] {
            var rejected = false
            do { _ = try GameFile.inspectWindowsPE(bad) } catch { rejected = true }
            precondition(rejected, "Should reject \(bad.lastPathComponent)")
        }
        print("PASS · a program for Windows PCs is refused, the game beside it found")
    }
    static func shareTests() throws {
        var g = Graphics(preset:7,output:.full)
        let plain = try SharedSetup.read(SharedSetup(graphics:g).code)
        precondition(plain == SharedSetup(graphics:g))
        g.scale = 50; g.sharpness = 0; g.generation = true; g.extraDetail = false; g.lightWorld = true; g.presentHz = 15; g.multiplier = 4
        g.sharpScreen = false; g.water = 2; g.viewDistance = 35; g.traffic = 0; g.crowds = 150; g.method = .motion
        g.steadyEdges = true; g.smoothLight = false; g.smoothGlass = true; g.screenBlur = false; g.darkCorners = false; g.heatHaze = true
        g.richPlants = true; g.richLight = false; g.fillScreen = false
        g.rayTracing = true; g.motionBlur = false; g.aimShade = true; g.fsr4 = true; g.scaling = .linear; g.steadyForty = true; g.quickResponse = false
        g.upscaler = .bilinear; g.upscalerMode = .quality; g.extraSharp = true; g.fineDetail = true; g.hdr = true
        // A setting added later must get a letter here too.
        precondition(Mirror(reflecting:g).children.allSatisfy { child in Mirror(reflecting:child.value).displayStyle != .optional || Mirror(reflecting:child.value).children.count == 1 },"Every setting is in this test")
        for mode in Steadiness.allCases.map(Optional.some) + [nil] {
            let one = SharedSetup(graphics:g,steadiness:mode)
            let bare = try SharedSetup.read(one.code)
            precondition(bare == one)
            let inMessage = try SharedSetup.read("try this:\n\(one.code.lowercased()). works great")
            precondition(inMessage == one)
        }
        let code = SharedSetup(graphics:g,steadiness:.balanced).code
        func fails(_ text: String,_ part: String) {
            do { _ = try SharedSetup.read(text); preconditionFailure("Accepted: \(text)") } catch { precondition(error.localizedDescription.contains(part),"\(text): \(error.localizedDescription)") }
        }
        fails("","No Silvex code"); fails("hello SILVEX 2.0","No Silvex code")
        for n in 9..<code.count { fails(String(code.prefix(n)),"not complete") }
        fails(code.replacingOccurrences(of:"S50",with:"S51"),"not complete"); fails(code + "7","not complete")
        // Right check, wrong contents: from a later version, or made by hand.
        func sealed(_ body: String) -> String { body + "-" + SHA256.hash(data:Data(body.utf8)).prefix(2).map { String(format:"%02X",$0) }.joined() }
        for body in ["SILVEX2-P7-O1080","SILVEX1-P99-O1080","SILVEX1-P7-O4320","SILVEX1-P7-O1080-D0","SILVEX1-P7-O1080-D1889568","SILVEX1-P7-O1080-S500","SILVEX1-P7-O1080-G2","SILVEX1-P7-O1080-R61","SILVEX1-P7-O1080-M9","SILVEX1-P7-O1080-N7"] { fails(sealed(body),"newer Silvex") }
        fails(sealed("SILVEX1-P7-P6-O1080"),"not complete")
        print("PASS · settings as a code: every setting, broken codes and codes from later versions")
    }
    static func steadyTests() {
        let own = SteadyPlay.World(view:50,traffic:35,crowds:10)
        func plan(_ mode: Steadiness = .balanced, fanless: Bool = true, fills: Bool = true, limit: Int? = 15) -> SteadyPlay {
            SteadyPlay(mode:mode,own:own,limit:limit,fills:fills,fanless:fanless)
        }
        @discardableResult func feed(_ p: inout SteadyPlay,_ seconds: Int,_ real: Double,_ heat: ProcessInfo.ThermalState,free: Int? = 13,pressed: Bool = false) -> Int {
            var writes = 0
            for _ in 0..<seconds where p.read(.init(real:real,heat:heat,free:free,pressed:pressed)) { writes += 1 }
            return writes
        }
        var p = plan()
        precondition(p.file == "draw=0.35\ntraffic=0.15\ncrowd=0.10\nrate=12\nfilter=edge\nnote=Cool  Saver 1\n")
        // Usual play on a warm Air: one new word for the counter, and no other change in ten minutes.
        precondition(feed(&p,600,9.5,.fair) == 1 && p.level == 1 && p.note == "Warm  Saver 1")
        // A real collapse: one step, and it stays there while speed goes up and down.
        feed(&p,60,6,.fair)
        precondition(p.level == 2 && p.made == nil && !p.file.contains("made=") && p.world == .init(view:30,traffic:10,crowds:10) && p.lighterScaling == .linear)
        for _ in 0..<20 { feed(&p,20,9.5,.fair); feed(&p,20,6,.fair) }
        let deep = p.level
        precondition(deep >= 2 && feed(&p,100,9.5,.fair) <= 1 && p.level == deep,"One good moment gives nothing back")
        feed(&p,4000,9.5,.fair)
        precondition(p.level == 1)
        feed(&p,2000,12,.nominal)
        precondition(p.level == 1,"A Mac without a fan stays at level 1")
        // Memory: on below 7 %, off above 10 %, whatever the speed.
        feed(&p,30,12,.nominal,free:5)
        precondition(p.memoryLow && p.level == 2 && p.note == "Memory low  Saver 2","\(p.level) \(p.memoryLow)")
        feed(&p,30,12,.nominal,free:9)
        precondition(p.memoryLow)
        feed(&p,1,12,.nominal,free:11)
        precondition(!p.memoryLow)
        p = plan(); feed(&p,30,12,.nominal,pressed:true)
        precondition(p.memoryLow)
        // 12 from the first second, cool or not. 15 did no better: in the open world all of them end near 8.
        p = plan(); feed(&p,300,12,.nominal); precondition(p.rate == 12)
        p = plan(limit:10); precondition(p.rate == 10)
        // With a fan nothing changes until it is needed, and all of it is given back.
        p = plan(fanless:false,limit:30)
        precondition(p.level == 0 && p.file == "note=Cool\n")
        feed(&p,60,12,.serious)
        precondition(p.level == 1 && p.rate == 12)
        precondition(feed(&p,3000,12,.fair) == 1 && p.level == 1,"No going back and forth while warm")
        feed(&p,300,12,.nominal)
        precondition(p.level == 0 && p.rate == nil && p.made == nil)
        // The limit and the made frames are only touched where 4x fills the screen. Off changes nothing at all.
        p = plan(fills:false,limit:20)
        precondition(p.rate == nil && p.made == nil && p.file.hasPrefix("draw=0.35"))
        p = plan(.off)
        precondition(p.file.isEmpty && feed(&p,100,3,.critical,free:1) == 0 && p.level == 0)
        precondition(plan(.coolest).made == 4)
        let low = SteadyPlay(mode:.balanced,own:.init(view:20,traffic:0,crowds:0),limit:10,fills:true,fanless:true)
        precondition(low.world == .init(view:20,traffic:0,crowds:0) && low.rate == 10 && !low.file.contains("draw") && !low.file.contains("rate"))
        // The early signs: warm, a tenth behind, and each frame takes the graphics chip longer. The old rule waited for 7.2 of 12.
        func early(_ p: inout SteadyPlay,_ seconds: Int,_ real: Double,_ ms: Double,pressure: Int = 1) {
            for _ in 0..<seconds { _ = p.read(.init(real:real,heat:.nominal,free:13,gpuTime:ms,pressure:pressure)) }
        }
        p = plan(); early(&p,40,12,60); precondition(p.level == 1,"Holding its limit is no reason")
        early(&p,60,10.4,72)
        precondition(p.level == 2,"It steps in before the speed is gone")
        p = plan(); early(&p,40,12,60); early(&p,60,10.4,60)
        precondition(p.level == 1,"Slower without more graphics time: a scene or the processor, not heat")
        p = plan(); early(&p,40,12,60,pressure:0); early(&p,60,10.4,72,pressure:0)
        precondition(p.level == 1,"A heavier scene on a cool Mac")
        // A step that does not help is not followed by more of them, except for memory.
        p = plan(); early(&p,40,12,60); early(&p,250,6,90)
        precondition(p.level == 2,"\(p.level)")
        early(&p,900,6,90); precondition(p.level == 2,"Nor later, at the same heat: \(p.level)")
        early(&p,90,6,90,pressure:2); precondition(p.level == 3,"A hotter Mac gets the next one")
        feed(&p,30,6,.fair,free:5); precondition(p.level == 4 && p.world == .init(view:20,traffic:0,crowds:5))
        feed(&p,200,6,.serious,free:5); precondition(p.level == SteadyPlay.highest && p.rate == 12)
        // While the speed still falls, the next one comes after a minute.
        p = plan(); early(&p,40,12,60); early(&p,20,10,75); early(&p,40,9,80); early(&p,40,7,95)
        precondition(p.level == 3,"\(p.level)")
        // Its own scaling is never replaced by a dearer one.
        let simple = SteadyPlay(mode:.balanced,own:own,limit:15,fills:true,fanless:true,scaling:.linear)
        precondition(simple.lighterScaling == nil && !simple.file.contains("filter"))
        precondition((0...4).contains(Hardware.pressure()))
        // Severe memory pressure (pressed + <5% free) steps down quickly on 16 GB Macs.
        p = plan(); feed(&p, 15, 12, .nominal, free: 4, pressed: true)
        precondition(p.memoryLow && p.level == 2, "Severe memory pressure should step down quickly: \(p.level)")
        precondition(plan().note.count <= 23 && p.note.count <= 23)
        precondition(Check.drive(isInternal:true).level == .good)
        precondition(Check.drive(isInternal:false).level == .note)
        var compatOpts = Options()
        compatOpts.flickerFix = true; compatOpts.brightShadows = true; compatOpts.customOutput = "2560x1080"
        precondition(compatOpts.environment["SILVEX_FLICKER_FIX"] == "1")
        precondition(compatOpts.environment["SILVEX_BRIGHT_SHADOWS"] == "1")
        precondition(compatOpts.customOutput == "2560x1080")
        print("PASS · steady play: starts light without a fan, one step at a time, gives back, never above the player's own")
    }
    static func holds(_ fine: Bool,line: Int = #line) { precondition(fine,"line \(line)") }
    static func counterTests() throws {
        // One of the two counters at a time, and what earlier versions saved still says the same.
        var o = try JSONDecoder().decode(Options.self,from:Data(#"{"sensitivity":1,"mouse":true,"smoothing":true,"hud":false}"#.utf8))
        holds(o.counter == .off && o.environment["SILVEX_HUD_LABEL"] == "0" && o.environment["SVX_METAL_FPS_OVERLAY"] == "0" && o.environment["SILVEX_METAL_HUD"] == nil && o.live == "hud=0\n")
        o.counter = .metal
        holds(o.counter == .metal && o.environment["SVX_METAL_FPS_OVERLAY"] == "0" && o.environment["SILVEX_METAL_HUD"] == "1" && o.environment["SILVEX_HUD_LABEL"] == "0" && o.live == "hud=0\n")
        let back = try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(o)); holds(back.counter == .metal)
        o.counter = .silvex
        holds(o.counter == .silvex && o.environment["SVX_METAL_FPS_OVERLAY"] == "1" && o.environment["SILVEX_METAL_HUD"] == nil && o.environment["SILVEX_HUD_LABEL"] == "0")
        holds(Options().counter == .silvex && Options().hidden == nil)
        // Hidden: turned off completely (no label, no draw), from the start and live. Older libraries default to shown.
        holds(o.live == "hud=100\n" && o.environment["SILVEX_HUD_OPACITY"] == "100")
        o.hidden = true
        holds(o.live == "hud=0\n" && o.environment["SVX_METAL_FPS_OVERLAY"] == "0" && o.environment["SILVEX_HUD_OPACITY"] == "0" && o.environment["SILVEX_HUD_LABEL"] == "0")
        let saved = try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(o)); holds(saved.hidden == true)
        o.counter = .metal
        holds(o.environment["SILVEX_METAL_HUD"] == nil && o.environment["SVX_METAL_FPS_OVERLAY"] == "0" && o.environment["SILVEX_HUD_LABEL"] == "0" && o.live == "hud=0\n")
        holds(try JSONDecoder().decode(Options.self,from:Data(#"{"sensitivity":1,"mouse":true,"smoothing":true,"hud":true,"faded":true}"#.utf8)).hidden == nil)
        print("PASS · Silvex's counter, Apple's Metal HUD or completely hidden")
    }
    static func newsTests(_ base: URL) throws {
        // A memory line of the engine once stood there as the reason a game had stopped.
        for line in ["\(EngineName.file)_metal: memory at periodic: device 5.7 GiB allocated of 25.0 GiB working set; residency set 3.4 GiB in 93 allocations",
                     "\(EngineName.file)_metal: display line: 600 frames shown, 4 left out","\(EngineName.file)_metal: alias pool heaps 1 (0.48 GiB)","msync: up and running."] { holds(Report.isNews(line)) }
        for line in ["\(EngineName.file)_metal: present command buffer failed: code 8","wineserver crashed, please enable coredumps","Rosetta is missing.","\(EngineName.file)_metal: fatal: no device"] { holds(!Report.isNews(line)) }
        let script = base.appendingPathComponent("stops.sh")
        func stopped(_ text: String) throws -> String {
            try Data(text.utf8).write(to:script)
            do { try Session.run(Job(script:script,arguments:[],environment:[:]),sample:{ _ in }); return "" } catch { return error.localizedDescription }
        }
        let memory = "print '\(EngineName.file)_metal: memory at periodic: device 5.7 GiB allocated of 25.0 GiB working set'\n"
        try holds(stopped(memory + "exit 3").hasPrefix("The game stopped with code 3"))
        try holds(stopped("print 'Rosetta is missing.'\n" + memory + "exit 1") == "Rosetta is missing.")
        print("PASS · the engine's news about memory and frames is never shown as the reason a game stopped")
    }
    static func saveFileTests(_ base: URL) throws {
        let fm = FileManager.default, root = base.appendingPathComponent("save test"), mine = root.appendingPathComponent("Mine"), theirs = root.appendingPathComponent("Theirs"), kept = root.appendingPathComponent("Save files")
        let set = "0009000000000001/00000000-0000-0000-0000-00007952987a"
        // As the engine writes one: numbered parts, and the list of them.
        func list(_ words: [String]) -> Data { words.reduce(into:Data()) { d,w in withUnsafeBytes(of:UInt32(w.utf8.count).littleEndian) { d.append(contentsOf:$0) }; d += Data(w.utf8) } }
        func save(_ root: URL,_ name: String,_ version: Int,_ text: String,whole: Bool = true,title: String = "7952987A") throws {
            let folder = root.appendingPathComponent("\(title)/saves/\(set)/\(name)/v\(version)")
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            try Data(text.utf8).write(to:folder.appendingPathComponent("0")); try Data("head".utf8).write(to:folder.appendingPathComponent("1"))
            if whole { try list([name,name,"Save Game Data","Save Game Header"]).write(to:folder.appendingPathComponent("manifest")) }
        }
        func text(_ root: URL,_ name: String) throws -> String? { try SaveFiles.read("7952987A",in:root)?.contents.files.first { $0.key.contains("/" + name + "/") && $0.key.hasSuffix("/0") }.map { String(decoding:$0.value,as:UTF8.self) } }
        try holds(SaveFiles.read("7952987A",in:mine) == nil && SaveFiles.titles(in:mine).isEmpty)
        try save(mine,"SARC0001~f3a9",3,"mine, older"); try save(mine,"SARC0001~f3a9",12,"mine"); try save(mine,"SARC0001~f3a9",13,"cut off",whole:false)
        try save(mine,"Player~333d",2,"me")
        try Data("private".utf8).write(to:mine.appendingPathComponent("7952987A/settings.ini"))
        // Each save was written at a time of its own.
        func written(_ root: URL,_ name: String,_ version: Int) throws -> TimeInterval { (try fm.attributesOfItem(atPath:root.appendingPathComponent("7952987A/saves/\(set)/\(name)/v\(version)/manifest").path)[.modificationDate] as! Date).timeIntervalSince1970 }
        try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:1_700_000_000)],ofItemAtPath:mine.appendingPathComponent("7952987A/saves/\(set)/SARC0001~f3a9/v12/manifest").path)
        try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:1_700_090_000)],ofItemAtPath:mine.appendingPathComponent("7952987A/saves/\(set)/Player~333d/v2/manifest").path)
        // The newest whole version of each, and nothing else.
        let now = try SaveFiles.read("7952987A",in:mine)!
        holds(now.contents.files.count == 6 && now.contents.files.keys.contains("\(set)/SARC0001~f3a9/v12/0") && SaveFiles.count(now.contents.files) == 2)
        try holds(text(mine,"SARC0001~f3a9") == "mine" && SaveFiles.titles(in:mine) == ["7952987A"])
        // To a file and to somebody else, who has saves of their own.
        let sent = root.appendingPathComponent("From me.svx")
        try SaveFiles.write(now.contents,info:SaveFiles.info(now.contents,saved:now.saved,name:"From me",origin:.copy),to:sent)
        // One from before Silvex 3.0.0, with the ending it had then.
        let older = root.appendingPathComponent("Older",isDirectory:true)
        try fm.createDirectory(at:older,withIntermediateDirectories:true)
        try fm.copyItem(at:sent,to:older.appendingPathComponent("From me.silvex")); try fm.copyItem(at:sent,to:older.appendingPathComponent("From me.svx"))
        try holds(Set(SaveFiles.list(older).map(\.id)) == ["From me.silvex","From me.svx"] && SaveFiles.open(older.appendingPathComponent("From me.silvex")).contents == now.contents)
        let whole = try Data(contentsOf:sent)
        try holds(SaveFiles.describe(sent).saves == 2 && SaveFiles.open(sent).contents == now.contents && whole.range(of:Data("mine".utf8)) == nil && whole.range(of:Data("private".utf8)) == nil)
        for secret in [NSUserName(),NSHomeDirectory()] where secret.count > 2 { holds(whole.range(of:Data(secret.utf8)) == nil) }
        try save(theirs,"SARC0007~aaaa",1,"theirs"); try save(theirs,"SARC0001~f3a9",40,"theirs too")
        try SaveFiles.use(sent,in:theirs,folder:kept,keptName:"Before switching")
        try holds(SaveFiles.read("7952987A",in:theirs)?.contents == now.contents && text(theirs,"SARC0007~aaaa") == nil)
        try holds(abs(SaveFiles.read("7952987A",in:theirs)!.saved.timeIntervalSince(now.saved)) < 2)
        // The game lists saves by date, so each keeps its own.
        let slot = try written(theirs,"SARC0001~f3a9",12), player = try written(theirs,"Player~333d",2)
        precondition(abs(slot-1_700_000_000) < 1 && abs(player-1_700_090_000) < 1,"dates of the saves: \(slot) \(player)")
        // Their own are kept, and one click brings them back.
        let before = SaveFiles.list(kept)
        holds(before.count == 1 && before[0].info.origin == .replaced && before[0].info.saves == 2)
        try SaveFiles.use(before[0].url,in:theirs,folder:kept,keptName:"Before switching")
        try holds(text(theirs,"SARC0007~aaaa") == "theirs" && text(theirs,"SARC0001~f3a9") == "theirs too" && SaveFiles.list(kept).count == 2)
        try holds(fm.contentsOfDirectory(atPath:theirs.appendingPathComponent("7952987A").path) == ["saves"])
        // Every single changed byte is noticed, and so is a file cut short. Nothing in the saves folder moves.
        let untouched = try SaveFiles.read("7952987A",in:theirs)!.contents, bad = root.appendingPathComponent("bad.svx")
        for at in stride(from:0,to:whole.count,by:max(1,whole.count/300)) {
            var other = whole; other[at] ^= 0x10; try other.write(to:bad)
            do { try SaveFiles.use(bad,in:theirs,folder:kept,keptName:"x"); preconditionFailure("Accepted a change at \(at)") } catch {}
        }
        for length in [0,4,8,12,40,whole.count/2,whole.count-1] { try whole.prefix(length).write(to:bad); do { _ = try SaveFiles.open(bad); preconditionFailure("Accepted \(length) bytes") } catch {} }
        try holds(SaveFiles.read("7952987A",in:theirs)!.contents == untouched)
        func refuses(_ data: Data,_ part: String) throws { try data.write(to:bad); do { _ = try SaveFiles.open(bad); preconditionFailure("Accepted") } catch { precondition(error.localizedDescription.contains(part),error.localizedDescription) } }
        try refuses(Data("PK zip of another launcher, quite long enough to be looked at".utf8),"not a Silvex save file"); try refuses(Data("SILVEXS2".utf8) + whole.dropFirst(8),"newer Silvex")
        // Made with the right seal but wrong inside: a path out of the folder, a save without a part, another game's number.
        func sealed(_ files: [String:Data],title: String = "7952987A") throws -> Data { let c = SaveFiles.Contents(title:title,files:files); return try SaveFiles.pack(c,info:SaveFiles.info(c,saved:Date(),name:"x",origin:.copy)) }
        let good = "\(set)/SARC0001~f3a9/v1/", parts = [good + "0":Data("a".utf8),good + "1":Data("b".utf8),good + "manifest":list(["n","n","a","b"])]
        try sealed(parts).write(to:bad); _ = try SaveFiles.open(bad)
        for path in ["../../evil","/etc/evil","\(set)/../../../v1/0","\(set)/SARC/v1/evil.dll","\(set)/a/b/v1/0","\(set)/../v1/0"] { var more = parts; more[path] = Data(); try refuses(sealed(more),"damaged"); holds(!SaveFiles.isPath(path)) }
        for part in ["0","1","manifest"] { var less = parts; less[good + part] = nil; try refuses(sealed(less),"damaged") }
        try refuses(sealed(parts,title:"../../x"),"damaged"); try refuses(sealed([:]),"damaged")
        // After games: a copy only when something new was saved, the newest five of those, and the player's own always.
        let auto = root.appendingPathComponent("Auto")
        for n in 1...8 {
            try save(mine,"SARC0001~f3a9",20+n,"game \(n)")
            _ = try SaveFiles.keep("7952987A",in:mine,folder:auto,name:"Automatic",origin:.automatic)
            try holds(SaveFiles.keep("7952987A",in:mine,folder:auto,name:"Automatic",origin:.automatic) == nil)
            if n == 2 { _ = try SaveFiles.keep("7952987A",in:mine,folder:auto,name:"My: best/one",origin:.copy) }
        }
        let all = SaveFiles.list(auto)
        precondition(all.filter { $0.info.origin == .automatic }.count == 5,"\(all.map { ($0.id,$0.info.origin,$0.info.made) })")
        holds( all.contains { $0.id == "My- best-one.svx" } && all.contains { (try? SaveFiles.open($0.url).contents.files["\(set)/SARC0001~f3a9/v28/0"]) == Data("game 8".utf8) })
        // Silvex ended in the middle of a switch: the player's own saves go back.
        let place = mine.appendingPathComponent("7952987A")
        try fm.moveItem(at:place.appendingPathComponent("saves"),to:place.appendingPathComponent(".saves-old-X")); try fm.createDirectory(at:place.appendingPathComponent(".saves-new-Y"),withIntermediateDirectories:true)
        SaveFiles.repair(mine)
        try holds(text(mine,"SARC0001~f3a9") == "game 8" && Set(fm.contentsOfDirectory(atPath:place.path)) == ["saves","settings.ini"])
        print("PASS · saves as .svx files, older .silvex files too: whole, sealed, switched and switched back, nothing lost, nothing let out")
    }
    static func modTests(_ base: URL) throws {
        let fm = FileManager.default, root = base.appendingPathComponent("mod test"), down = root.appendingPathComponent("downloads")
        try fm.createDirectory(at:down,withIntermediateDirectories:true)
        // The first bytes of a Windows plugin, with a version block and any text.
        func plugin(_ text: String = "", version: (UInt8,UInt8) = (0,0), machine: [UInt8] = [0x64,0x86]) -> Data {
            var d = Data(count:512)
            d[0] = 0x4D; d[1] = 0x5A; d[0x3C] = 0x80; d[0x80] = 0x50; d[0x81] = 0x45; d[0x84] = machine[0]; d[0x85] = machine[1]
            for (i,b) in [0xBD,0x04,0xEF,0xFE,0,0,1,0,version.1,0,version.0,0,0,0,0,0].enumerated() { d[0x100+i] = UInt8(b) }
            return d + Data(text.utf8)
        }
        func put(_ path: String,_ data: Data) throws -> URL {
            let url = down.appendingPathComponent(path)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:url)
            return url
        }
        func zip(_ name: String,_ folder: String) throws -> URL {
            let out = down.appendingPathComponent(name), task = Process()
            task.executableURL = URL(fileURLWithPath:"/usr/bin/bsdtar")
            task.arguments = ["-a","-cf",out.path,"-C",down.appendingPathComponent(folder).path,"."]
            try task.run(); task.waitUntilExit()
            precondition(task.terminationStatus == 0)
            return out
        }
        func refused(_ lib: inout ModLibrary,_ url: URL,_ part: String) {
            let before = lib.mods
            do { try lib.add(url); preconditionFailure("Accepted: \(url.lastPathComponent)") } catch { precondition(error.localizedDescription.contains(part),error.localizedDescription) }
            precondition(lib.mods == before)
        }
        let place = root.appendingPathComponent("Mods")
        var lib = ModLibrary(place)
        precondition(lib.active == nil && lib.isOn && lib.mods.isEmpty)
        // As a mod is really packed: the plugin and its settings in one folder, its host in another, things to read beside them.
        _ = try put("boat/Boat/mods/BigBoat.dll",plugin("needs ViceHook.dll",version:(1,2)))
        _ = try put("boat/Boat/mods/BigBoat.ini",Data("speed = 100".utf8))
        _ = try put("boat/Boat/mods/data/waves.dat",Data("w".utf8))
        _ = try put("boat/Boat/Host 3/ViceHook.dll",plugin(version:(0,31)))
        _ = try put("boat/Boat/READ ME FIRST.txt",Data("hello".utf8))
        _ = try put("boat/Boat/source.zip",Data("zip".utf8))
        let boat = try zip("boat.zip","boat")
        try holds(lib.add(boat) == ["Big Boat"])
        precondition(lib.mods.count == 1 && lib.mods[0].version == "1.2" && lib.mods[0].needsHost && lib.hostVersion == "0.31" && !lib.lacksHost(lib.mods[0]))
        func on(_ name: String) -> Bool { fm.fileExists(atPath:lib.on.appendingPathComponent(name).path) }
        precondition(on("BigBoat.dll") && on("BigBoat.ini") && on("data/waves.dat") && on("ViceHook.dll") && !on("READ ME FIRST.txt") && !on("source.zip"))
        precondition(lib.active == lib.on)
        // The player's own settings stay when the mod is added again, and an older host does not replace a newer one.
        let own = lib.on.appendingPathComponent("BigBoat.ini")
        try Data("speed = 120".utf8).write(to:own)
        _ = try put("boat/Boat/Host 3/ViceHook.dll",plugin(version:(0,30)))
        _ = try put("boat/Boat/mods/BigBoat.dll",plugin("needs ViceHook.dll",version:(1,3)))
        try lib.add(zip("boat2.zip","boat"))
        try holds(lib.mods.count == 1 && lib.mods[0].version == "1.3" && lib.hostVersion == "0.31" && String(contentsOf:own,encoding:.utf8) == "speed = 120")
        // Off: nothing of it is left where the engine looks, and its host goes with it. On again: all of it is back.
        try lib.set(lib.mods[0].id,enabled:false)
        precondition(lib.active == nil && !on("BigBoat.dll") && !on("data") && !on("ViceHook.dll"))
        try lib.set(lib.mods[0].id,enabled:true)
        try holds(on("BigBoat.dll") && on("data/waves.dat") && on("ViceHook.dll") && String(contentsOf:own,encoding:.utf8) == "speed = 120")
        // A single plugin, one of a name that ends like another's, and what the engine says about them.
        try lib.add(put("one/Boat.asi",plugin()))
        lib.beginGame()
        lib.heard(#"2026-01-01T00:00:00Z  INFO engine::mods: mods: loaded path=Z:\Users\a b\Mods\On\BigBoat.dll"#)
        precondition(lib.mods[0].last == .loaded && lib.mods[1].last == nil)
        lib.heard(#"WARN mods: LoadLibraryW failed path=Z:\Mods\On\Boat.asi code=126"#)
        precondition(lib.mods[1].last == .failed && lib.mods[0].last == .loaded)
        // Kept for the next start.
        lib.endGame()
        precondition(ModLibrary(place).mods == lib.mods)
        try lib.turn(false); precondition(lib.active == nil); try lib.turn(true)
        // Two that bring the same file.
        _ = try put("clash/Other.dll",plugin()); _ = try put("clash/BigBoat.ini",Data())
        refused(&lib,down.appendingPathComponent("clash"),"Big Boat already brings")
        // What cannot work, and why.
        _ = try put("rpf/update.rpf",Data([1])); refused(&lib,down.appendingPathComponent("rpf"),"replaces files inside the game")
        _ = try put("dx/dxgi.dll",plugin()); refused(&lib,down.appendingPathComponent("dx"),"Metal")
        _ = try put("loader/dinput8.dll",plugin()); refused(&lib,down.appendingPathComponent("loader"),"only need the mod")
        _ = try put("empty/read.txt",Data()); refused(&lib,down.appendingPathComponent("empty"),"nothing Silvex can load")
        refused(&lib,try put("x86/Old.dll",plugin(machine:[0x4C,0x01])),"64-bit")
        refused(&lib,try put("text/Text.dll",Data("hello".utf8)),"not a Windows plugin")
        refused(&lib,try put("broken.zip",Data("no zip".utf8)),"Could not unpack")
        try fm.createDirectory(at:down.appendingPathComponent("link"),withIntermediateDirectories:true)
        try fm.createSymbolicLink(atPath:down.path + "/link/Evil.dll",withDestinationPath:"/etc/hosts")
        refused(&lib,try zip("link.zip","link"),"links"); refused(&lib,down.appendingPathComponent("link"),"links")
        let escape = Process()
        escape.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        escape.arguments = ["-I","-c","import sys,zipfile; z=zipfile.ZipFile(sys.argv[1],'w'); z.writestr('../../Evil.dll',b'MZ'); z.close()",down.path + "/escape.zip"]
        try escape.run(); escape.waitUntilExit()
        refused(&lib,down.appendingPathComponent("escape.zip"),"outside its own folder")
        precondition(!fm.fileExists(atPath:root.path + "/Evil.dll") && !fm.fileExists(atPath:place.path + "/Evil.dll"))
        for mod in lib.mods { try lib.remove(mod.id) }
        try holds(lib.mods.isEmpty && !on("BigBoat.dll") && !on("ViceHook.dll") && fm.contentsOfDirectory(atPath:lib.on.path).isEmpty)
        try holds(!fm.contentsOfDirectory(atPath:place.path).contains { $0.hasPrefix(".adding") })
        print("PASS · mods are unpacked safely, switched on and off with their settings, and explained when they cannot work")
    }
    static func updateTests(_ base: URL) throws {
        func answer(_ tag: String,digest: String? = "sha256:" + String(repeating:"a",count:64),url: String = "https://github.com/zidhuship/silvex/releases/download/v9/Silvex.dmg") -> Data {
            var asset: [String:Any] = ["name":"Silvex.dmg","size":5,"browser_download_url":url]
            asset["digest"] = digest
            return try! JSONSerialization.data(withJSONObject:["tag_name":tag,"body":"## New\n- **Mods** and `more`, see [this](https://x.y)","assets":[asset],"draft":false,"prerelease":false])
        }
        let found = try SelfUpdate.read(answer("v2.10.0"),current:"2.9.1")!
        precondition(found.version == "2.10.0" && found.sha256.count == 64 && found.notes == "New\n• Mods and more, see this")
        for same in ["2.4.0","v2.4.0","2.4","2.3.9"] { try holds(SelfUpdate.read(answer(same),current:"2.4.0") == nil) }
        for bad in [answer("v9.0.0",digest:nil),answer("v9.0.0",digest:"md5:1"),answer("v9.0.0",url:"http://github.com/zidhuship/silvex/releases/download/a"),
                    answer("v9.0.0",url:"https://github.com.evil.com/zidhuship/silvex/releases/download/a"),answer("v9.0.0",url:"https://github.com/someone/else/releases/download/a"),
                    answer("nightly"),Data("<html>".utf8)] {
            do { _ = try SelfUpdate.read(bad,current:"2.4.0"); preconditionFailure("Accepted") } catch {}
        }
        // The whole install, with an app of its own on an image of its own.
        let fm = FileManager.default, root = base.appendingPathComponent("update test"), place = root.appendingPathComponent("Applications")
        func app(_ version: String,in folder: URL,id: String = "test.silvex.update") throws -> URL {
            let app = folder.appendingPathComponent("Silvex.app"), inside = app.appendingPathComponent("Contents")
            try fm.createDirectory(at:inside.appendingPathComponent("MacOS"),withIntermediateDirectories:true)
            try fm.copyItem(atPath:"/usr/bin/true",toPath:inside.path + "/MacOS/Silvex")
            try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":id,"CFBundleShortVersionString":version,"CFBundleExecutable":"Silvex","CFBundlePackageType":"APPL"],format:.xml,options:0).write(to:inside.appendingPathComponent("Info.plist"))
            try tool("/usr/bin/codesign",["--force","--sign","-",app.path])
            return app
        }
        func tool(_ path: String,_ arguments: [String]) throws {
            let task = Process()
            task.executableURL = URL(fileURLWithPath:path); task.arguments = arguments
            task.standardOutput = FileHandle.nullDevice; task.standardError = FileHandle.nullDevice
            try task.run(); task.waitUntilExit()
            precondition(task.terminationStatus == 0,path)
        }
        func version(_ app: URL) -> String? { (NSDictionary(contentsOf:app.appendingPathComponent("Contents/Info.plist")) as? [String:Any])?["CFBundleShortVersionString"] as? String }
        let here = try app("1.0",in:place), disk = root.appendingPathComponent("new")
        _ = try app("1.1",in:disk)
        let image = root.appendingPathComponent("get/Silvex.dmg")
        try fm.createDirectory(at:image.deletingLastPathComponent(),withIntermediateDirectories:true)
        try tool("/usr/bin/hdiutil",["create","-srcfolder",disk.path,"-format","UDZO",image.path])
        do { try SelfUpdate.install(image,over:here,version:"1.2"); preconditionFailure("Accepted another version") } catch { precondition(error.localizedDescription.contains("not Silvex 1.2"),error.localizedDescription) }
        precondition(version(here) == "1.0")
        try SelfUpdate.install(image,over:here,version:"1.1")
        try holds(version(here) == "1.1" && fm.contentsOfDirectory(atPath:place.path) == ["Silvex.app"])
        try holds(SelfUpdate.digest(image).count == 64)
        print("PASS · updates: only a newer, checked download of this project, and the app is replaced whole")
    }
    @MainActor static func airTests() throws {
        let easy = Graphics.easy
        defer { Graphics.easy = easy }
        Graphics.easy = true
        let fast = Graphics.air(fine:false), fine = Graphics.air(fine:true)
        precondition(fast.render == "864 × 480" && fast.frames == 4 && fast.viewPercent == 30 && fast.trafficPercent == 10 && !fast.edges && !fast.light)
        precondition(fine.render == "1120 × 624" && fine.frames == 4 && fine.edges && fine.viewPercent == 35)
        // What the page shows is what the launcher renders: 3x and 4x need 45 %.
        var g = Graphics(preset:6); g.generate(4); precondition(g.percent == 45 && g.environment["SILVEX_SCALE"] == "45")
        g.generate(2); precondition(g.percent == 40)
        precondition(fast.environment["SILVEX_SCALING"] == nil && fast.enlarged == .edge && fast.environment["SILVEX_FSR4"] == nil)
        g.scaling = .metalfx; precondition(g.environment["SILVEX_SCALING"] == "metalfx" && g.custom)
        g.sharpScreen = false; precondition(g.enlarged == .linear && g.environment["SILVEX_SCALING"] == nil)
        let line = "FPS_SAMPLE t=6 duration=1 real=12 generated=48 queue=0 built=5 max_ms=90 gpu_ms=61.50 delay_ms=74.2 us=1"
        let new = Sample.read(line)!, old = Sample.read("FPS_SAMPLE t=6 duration=1 real=12 generated=48 queue=0 built=5 max_ms=90 us=1")!
        precondition(new.gpuTime == 61.5 && new.delay == 74.2 && old.gpuTime == nil && old.delay == nil && new.total == 60)
        precondition(Sample.read(line.replacingOccurrences(of:"74.2",with:"-1.0"))!.delay == nil)
        var forty = Graphics.forty
        precondition(forty.environment["SVX_FG_TARGET"] == "40" && forty.frames == 4 && forty.custom && forty != fast && forty.render == "960 × 544" && forty.viewPercent == 30 && forty.edges && forty.sharpen == 20 && fast.environment["SVX_FG_TARGET"] == nil)
        // 4x responds at once unless told otherwise. 2x has no such frames.
        holds(forty.isQuick && forty.environment["SVX_FG_AHEAD"] == "1" && fast.isQuick && fast.environment["SVX_FG_AHEAD"] == "1")
        forty.quickResponse = false; holds(!forty.isQuick && forty.environment["SVX_FG_AHEAD"] == nil); forty.quickResponse = nil
        var asked = fast; asked.fillScreen = false; holds(!asked.isQuick); asked.fillScreen = nil; asked.quickResponse = false; holds(!asked.isQuick && asked.custom); asked.quickResponse = nil; asked.generate(2); holds(!asked.isQuick && asked.environment["SVX_FG_AHEAD"] == nil)
        asked.quickResponse = true; holds(asked.isQuick && asked.environment["SVX_FG_AHEAD"] == "1"); asked.quickResponse = nil
        asked.generate(3); holds(asked.isQuick && asked.environment["SVX_FG_AHEAD"] == "1" && !asked.fills); asked.generate(1); holds(!asked.isQuick)
        // The upscaler: a start value, the same for the engine to read during play, and nothing of it beside FSR 4.
        var up = fast
        holds(up.environment["SILVEX_UPSCALER"] == nil && up.live == "up=metalfx\ncas=0\ndetail=1\n" && up.details && up.environment["SILVEX_FINE_DETAIL"] == nil && up.environment["SILVEX_HDR"] == nil)
        up.fineDetail = false; up.hdr = true
        holds(up.custom && !up.details && up.live == "up=metalfx\ncas=0\ndetail=0\n" && up.environment["SILVEX_FINE_DETAIL"] == "0" && up.environment["SILVEX_HDR"] == "1" && up.summary.contains("HDR"))
        up.fineDetail = nil; up.hdr = nil
        // The best picture: the largest render the game takes at 1080p, forty shown a second.
        let best = Graphics.best
        holds(best.render == "1264 × 720" && best.holdsForty && best.details && best.edges && best.light && best.viewPercent == 50 && best.custom)
        up.upscaler = .fsr3; up.extraSharp = true
        holds(up.custom && up.environment["SILVEX_UPSCALER"] == "fsr3" && up.environment["SILVEX_CAS"] == "1" && !up.details && up.live == "up=fsr3\ncas=1\ndetail=1\n" && up.summary.contains("FSR 3.1, extra sharpening"))
        up.fsr4 = true; holds(up.environment["SILVEX_UPSCALER"] == nil && up.live.isEmpty); up.fsr4 = nil
        holds(up.qualities.map(\.0) == [66,59,50]); up.generate(2); up.scale = 33
        holds(up.qualities.map(\.0) == [66,59,50,33] && up.percent == 33 && up.environment["SILVEX_SCALE"] == "33"); up.generate(4); holds(up.percent == 45)
        up.generate(2); try holds(SharedSetup.find(SharedSetup(graphics:up).short) == SharedSetup(graphics:up))
        forty.generate(2); precondition(forty.environment["SVX_FG_TARGET"] == nil)
        // Chosen in an earlier build, it moves along with the set. One that was changed by hand does not.
        for own in [false,true] {
            var saved = Library(), g = Graphics.earlierForty[0]
            if own { g.viewDistance = 77 }
            saved.games = [Game(name:"A",path:"/a/a.exe",preset:7,graphics:g)]
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
            try saved.save(to:file)
            try holds(Library.openForUpgrade(at:file).games[0].graphics == (own ? g : .forty))
        }
        // It is one of the choices on a MacBook Air M5, in place of the largest picture, and is recognised again.
        let store = Store(preview:true)
        holds(store.picks == [6,7,8,10,40]); store.pick(40)
        holds(store.library.graphics == .forty && store.picked == 40 && !store.library.automatic)
        store.pick(8); holds(store.picked == 8); store.pick(0); holds(store.picked == 0)
        Graphics.easy = false; holds(store.picks == [6,7,8,10,9]); Graphics.easy = true
        var run = Benchmark()
        for n in 0...60 { run.record(Sample(real:12,total:60,duration:1,time:Double(n),gpuTime:60,delay:80),settled:true,constrained:false,pressure:n == 30 ? 2 : 0) }
        let report = RunReport(run,profile:fast)!
        precondition(abs(report.perFrame! - 60) < 0.001 && abs(report.delay! - 80) < 0.001 && report.pressure == 2)
        print("PASS · sets for a MacBook Air, screen scaling, and delay, graphics time and heat kept apart")
    }
    static func shortCodeTests() throws {
        let easy = Graphics.easy, rays = Graphics.rays
        defer { Graphics.easy = easy; Graphics.rays = rays }
        Graphics.rays = true
        for here in [true,false] {
            Graphics.easy = here
            // Every preset, and the two well-known sets, are six characters. So is one more change.
            var usual = Preset.all.map { Graphics(preset:$0.id) }
            for id in Preset.visible.map(\.id) {
                var long = Graphics(preset:id); long.playLong(true); usual.append(long)
                var sharp = Graphics(preset:id); sharp.traceSharp(); usual.append(sharp)
                var one = Graphics(preset:id); one.scale = 60; usual.append(one)
                one = Graphics(preset:id); one.rayTracing = true; usual.append(one)
            }
            usual += [.air(fine:false),.air(fine:true),.forty,.best]
            for g in usual {
                let code = SharedSetup(graphics:g).short
                let back = try SharedSetup.find(code)
                precondition(code.count == 6 && back == SharedSetup(graphics:g),"\(code) for \(g)")
            }
            // Any mix of settings comes back exactly, also typed in small letters with spaces or inside a message.
            for n in 0..<4000 {
                var g = Graphics(preset:Preset.all.randomElement()!.id,output:Output.allCases.randomElement()!)
                func maybe<T>(_ value: T) -> T? { Int.random(in:0..<3) == 0 ? value : nil }
                g.scale = maybe(.random(in:40...100)); g.sharpness = maybe(.random(in:0...100)); g.multiplier = maybe(.random(in:2...4)); g.water = maybe(.random(in:0...2))
                g.viewDistance = maybe(.random(in:20...150)); g.traffic = maybe(.random(in:0...150)); g.crowds = maybe(.random(in:0...150))
                g.presentHz = maybe(Graphics.rates.randomElement()!); g.method = maybe(FrameMethod.allCases.randomElement()!)
                for path in [\Graphics.generation,\.extraDetail,\.lightWorld,\.sharpScreen,\.steadyEdges,\.smoothLight,\.smoothGlass,\.screenBlur,\.darkCorners,
                             \.heatHaze,\.richPlants,\.richLight,\.fillScreen,\.rayTracing,\.motionBlur,\.aimShade,\.fsr4] { g[keyPath:path] = maybe(Bool.random()) }
                g.steadyForty = maybe(Bool.random()); g.quickResponse = maybe(Bool.random())
                g.upscaler = maybe(Upscaler.allCases.randomElement()!); g.extraSharp = maybe(Bool.random()); g.fineDetail = maybe(Bool.random()); g.hdr = maybe(Bool.random())
                g.scaling = maybe(Scaling.allCases.randomElement()!)
                let one = SharedSetup(graphics:g,steadiness:maybe(Steadiness.allCases.randomElement()!)), code = one.short
                let typed = n % 2 == 0 && !code.contains("-") ? " " + code.lowercased().prefix(3) + " " + code.lowercased().dropFirst(3) : "here is my code: \(code), enjoy"
                let back = try SharedSetup.find(typed)
                precondition(back == one,code)
                // Another kind of Mac gets what the sender saw (short codes encode sender Mac type).
                if !code.contains("-") {
                    let seen = (g.frames,g.percent,g.sharpen,g.edges,g.light,g.glass)
                    Graphics.easy = !here
                    let there = try SharedSetup.find(code).graphics
                    precondition(there.frames == seen.0 && there.percent == seen.1 && there.sharpen == seen.2 && there.edges == seen.3 && there.light == seen.4 && there.glass == seen.5,code)
                    Graphics.easy = here
                }
            }
        }
        // A typing mistake is noticed nearly always, and the question before use shows the rest.
        let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        var g = Graphics(preset:7); g.scale = 55
        let code = Array(SharedSetup(graphics:g).short)
        var missed = 0, tried = 0
        for i in code.indices { for letter in letters where letter != code[i] {
            var wrong = code; wrong[i] = letter; tried += 1
            if (try? SharedSetup.find(String(wrong))) != nil { missed += 1 }
        } }
        precondition(missed * 50 < tried,"\(missed) of \(tried) mistakes missed")
        for text in ["","K7M","silvex settings please","Download the newest version","https://example.com/something/whatever"] {
            do { _ = try SharedSetup.find(text); preconditionFailure("Accepted: \(text)") } catch { precondition(error.localizedDescription.contains("not a Silvex code")) }
        }
        // Codes from 2.0 still work.
        let old = try SharedSetup.find("try " + SharedSetup(graphics:g).code)
        precondition(old.graphics == g)
        print("PASS · six-character codes: every setting comes back, on either kind of Mac. \(missed) of \(tried) single mistakes get through")
    }
    static func rayTests() throws {
        let real = Graphics.rays
        defer { Graphics.rays = real }
        Graphics.rays = true
        var g = Graphics(preset:7)
        precondition(g.environment["SILVEX_RAYS"] == nil && !g.custom && g.environment["SILVEX_MOTION_BLUR"] == nil,"Off unless turned on")
        g.traceSharp()
        let env = g.environment
        precondition(g.tracesSharp && g.custom && g.frames == 2 && g.render == "1264 × 720")
        for (name,value) in ["RAYS":"1","SCALE":"66","SHARP":"58","FG":"1","FG_MULTIPLIER":"2","STEADY_EDGES":"1","SCREEN_BLUR":"0","HEAT_HAZE":"0","DARK_CORNERS":"0"] {
            precondition(env["SILVEX_"+name] == value,name)
        }
        precondition(env["SILVEX_SMOOTH_LIGHT"] == nil && env["SILVEX_SMOOTH_GLASS"] == nil && g.lightWorld == true)
        let copy = try SharedSetup.read(SharedSetup(graphics:g).code)
        precondition(copy.graphics == g)
        Graphics.rays = false
        precondition(g.environment["SILVEX_RAYS"] == nil,"A code from a newer Mac does not turn it on where the GPU cannot")
        let easy = Graphics.easy
        defer { Graphics.easy = easy }
        Graphics.easy = true
        precondition(Graphics.refined(.find(7)).longSession && !Graphics.refined(.find(7),linked:true).longSession)
        Graphics.easy = false
        precondition(Graphics.refined(.find(7)) == Graphics(preset:7))
        // Automatic on a MacBook Air M5 is the maker's own set. Every other Mac keeps what it had.
        let air = Graphics.airM5
        defer { Graphics.airM5 = air }
        Graphics.easy = true; Graphics.airM5 = true
        try holds(SharedSetup.find("5G10H8DT418SKA5PY1M") == SharedSetup(graphics:.home) && SharedSetup(graphics:.home).short == "5G10H8DT418SKA5PY1M")
        let home = Graphics.home
        holds(home.render == "640 × 368" && home.output == .hd && home.frames == 2 && home.title == "MacBook Air M5" && home.resolvedRate(fanless:true) == 20)
        if Graphics.auto().preset == 7 {
            var lib = Library(games:[Game(name:"A",path:"/a/a.exe",preset:8,graphics:Graphics(preset:8)),Game(name:"B",path:"/b/b.exe",preset:8,graphics:Graphics(preset:8))])
            lib.defaultAutomatic = true; lib.games[0].automatic = true; lib.selected = lib.games[1].id
            lib.refreshAutomatic()
            holds(lib.defaultGraphics == home && lib.games[0].graphics == home && lib.games[1].graphics == Graphics(preset:8))
            holds(Graphics.chosen(linked:true) == Graphics.refined(.find(7),linked:true))
            Graphics.airM5 = false; lib.refreshAutomatic()
            holds(lib.games[0].graphics == Graphics.refined(.find(7)) && lib.games[0].graphics != home && home.title == "Smooth 1080")
        }
        print("PASS · ray tracing: opt-in, its own picture, only where the GPU has it. A Mac without a fan starts light")
    }
    /// A helper that left its parent and runs from elsewhere is found by the folder it works in. Older ones are not touched.
    static func sweepTests(_ root: URL) throws {
        let folder = root.appendingPathComponent("Swept engine"), inside = folder.appendingPathComponent("drive_c")
        try FileManager.default.createDirectory(at:inside,withIntermediateDirectories:true)
        func helper() throws -> Process {
            let task = Process()
            task.executableURL = URL(fileURLWithPath:"/bin/sleep"); task.arguments = ["30"]; task.currentDirectoryURL = inside
            try task.run()
            return task
        }
        let old = try helper()
        usleep(1_100_000)
        let start = Date()
        let new = try helper()
        usleep(200_000)
        precondition(Set(Running.strays(under:folder,in:Running.parents())) == [old.processIdentifier,new.processIdentifier])
        Running.sweep(since:start,under:folder,grace:0)
        new.waitUntilExit()
        precondition(old.isRunning)
        // At the next start: what is left and idle, but nothing while a script or a game works there, or just after it began.
        let later = Date().addingTimeInterval(120), all = Running.parents()
        precondition(Running.idle(under:folder,in:all).isEmpty && Running.idle(under:folder,in:all,now:later) == [old.processIdentifier])
        let script = Process()
        script.executableURL = URL(fileURLWithPath:"/bin/bash"); script.arguments = ["-c","sleep 20; true"]; script.currentDirectoryURL = inside
        try script.run()
        usleep(200_000)
        precondition(Running.idle(under:folder,in:Running.parents(),now:later).isEmpty)
        script.terminate(); old.terminate()
        print("PASS · helpers a session leaves behind are ended, others are not")
    }
    /// A game stopped where it is and let go on. With stand-ins only: no game and no Wine is touched.
    static func suspendTests(_ root: URL) throws {
        typealias P = Suspend.Phase
        // Each step in its turn, and nothing out of turn.
        var phase = P.playing
        for (event,want) in [(Suspend.Event.wake,P.playing),(.frame,.playing),(.stopped,.playing),(.ask,.suspending),(.ask,.suspending),(.wake,.suspending),
                             (.stopped,.suspended),(.ask,.suspended),(.frame,.suspended),(.failed,.suspended),(.wake,.resuming),(.ask,.resuming),
                             (.stopped,.resuming),(.frame,.playing),(.ask,.suspending),(.failed,.playing)] {
            phase = Suspend.next(phase,event)
            precondition(phase == want,"\(event) gave \(phase)")
        }
        precondition(Suspend.next(Suspend.next(.suspended,.wake),.late) == .playing)
        for one in [P.playing,.suspending,.suspended,.resuming] { precondition(Suspend.next(one,.ended) == .playing) }
        // The engine is asked to hold the clock for as long as the game is stopped, and no longer.
        precondition(Suspend.live(.suspending) == "hold=1\n" && Suspend.live(.suspended) == "hold=1\n" && Suspend.live(.playing).isEmpty && Suspend.live(.resuming).isEmpty)
        precondition(Suspend.heard("2026-12-30T10:00:00Z  INFO SILVEX_HOLD on") == true && Suspend.heard("INFO SILVEX_HOLD off held_ms=61234") == false && Suspend.heard("SILVEX_LIVE asked") == nil)
        // The engine also says when the clock alone stands and runs. Only its word about the hold counts.
        precondition(Suspend.heard("INFO SILVEX_HOLD clock stands") == nil && Suspend.heard("INFO SILVEX_HOLD clock runs held_ms=61234") == nil)
        // Wine's server is stopped last and runs first. Never Silvex itself, and nobody twice.
        let names: [pid_t:String] = [10:"zsh",11:"wineserver",12:"silvex.exe",13:"wineserver64",14:"winedevice.exe"]
        precondition(Suspend.order([10,11,12,13,14,12,getpid(),0,1],names:names) == [10,12,14,11,13])
        precondition(Suspend.order([],names:[:]).isEmpty)
        precondition(Suspend.length(since:Date(timeIntervalSince1970:0),now:Date(timeIntervalSince1970:59)) == "less than a minute")
        precondition(Suspend.length(since:Date(timeIntervalSince1970:0),now:Date(timeIntervalSince1970:3 * 3600 + 5 * 60)) == "3 h 5 min")

        let fm = FileManager.default
        let folder = root.appendingPathComponent("Held engine"), inside = folder.appendingPathComponent("drive_c"), record = root.appendingPathComponent("Suspended test.json")
        try fm.createDirectory(at:inside,withIntermediateDirectories:true)
        func start(_ tool: String,_ arguments: [String],in place: URL) throws -> Process {
            let task = Process()
            task.executableURL = URL(fileURLWithPath:tool); task.arguments = arguments; task.currentDirectoryURL = place
            task.standardOutput = FileHandle.nullDevice; task.standardError = FileHandle.nullDevice
            try task.run()
            return task
        }
        func wait(_ what: () -> Bool) -> Bool {
            for _ in 0..<100 { if what() { return true }; usleep(50_000) }
            return what()
        }
        // A game with two children, a helper that left the family but works in the engine's folder, and a stranger.
        let game = try start("/bin/bash",["-c","sleep 90 & sleep 90 & wait"],in:root)
        let helper = try start("/bin/sleep",["90"],in:inside), stranger = try start("/bin/sleep",["90"],in:root)
        let started = [game,helper,stranger]
        defer { for task in started { kill(task.processIdentifier,SIGKILL) }; try? fm.removeItem(at:record) }
        precondition(wait { Running.family(of:game.processIdentifier,in:Running.parents()).count == 3 })
        let family = Set(Running.family(of:game.processIdentifier,in:Running.parents()))
        let mine = family.union([helper.processIdentifier])
        guard let held = Suspend.stop(root:game.processIdentifier,under:folder,record:record) else { fatalError("Nothing was stopped") }
        precondition(Set(held.pids.map(\.pid)) == mine && held.launcher == getpid())
        precondition(wait { mine.allSatisfy(Suspend.isStopped) } && !Suspend.isStopped(stranger.processIdentifier) && !Suspend.isStopped(getpid()))
        precondition(Suspend.read(record) == held)
        // Stopped is not ended: the game is still there, and its record says since when.
        precondition(game.isRunning && abs(held.since.timeIntervalSinceNow) < 30)
        precondition(Suspend.resume(record:record) == 4 && wait { !mine.contains(where:Suspend.isStopped) } && !fm.fileExists(atPath:record.path))
        precondition(Suspend.resume(record:record) == 0 && Suspend.left(record:record) == .nothing)
        precondition(held.root?.pid == game.processIdentifier && Suspend.next(.playing,.found) == .suspended && Suspend.next(.suspended,.found) == .suspended)

        // A number that macOS gave to another program since is left alone.
        guard let again = Suspend.stop(root:game.processIdentifier,under:folder,record:record), wait({ mine.allSatisfy(Suspend.isStopped) }) else { fatalError("Not stopped again") }
        var other = again
        other.pids = again.pids.map { .init(pid:$0.pid,started:$0.started + 100) }
        other.root = again.root.map { .init(pid:$0.pid,started:$0.started + 100) }
        precondition(Suspend.wake(other) == 0)
        usleep(100_000)
        precondition(mine.allSatisfy(Suspend.isStopped))
        // The next Silvex, after a quit: the game is there and stopped, and nothing about it changed by looking.
        precondition(Suspend.left(record:record) == .held(again,stopped:true) && mine.allSatisfy(Suspend.isStopped) && fm.fileExists(atPath:record.path))
        // After a restart of the Mac the numbers belong to nobody or to others: the record is cleared, never a stuck state, and
        // no stranger hears of it.
        try JSONEncoder().encode(other).write(to:record,options:.atomic)
        precondition(Suspend.left(record:record) == .gone && !fm.fileExists(atPath:record.path) && Suspend.left(record:record) == .nothing)
        precondition(mine.allSatisfy(Suspend.isStopped))
        try Data("not a record".utf8).write(to:record)
        precondition(Suspend.left(record:record) == .gone && !fm.fileExists(atPath:record.path))
        // Its first process ended while Silvex was away: the helpers run again, to end by themselves.
        var orphan = again
        orphan.root = other.root
        try JSONEncoder().encode(orphan).write(to:record,options:.atomic)
        precondition(Suspend.left(record:record) == .gone && wait { !mine.contains(where:Suspend.isStopped) })
        // Something else let it go on: it is found running.
        try JSONEncoder().encode(again).write(to:record,options:.atomic)
        precondition(Suspend.left(record:record) == .held(again,stopped:false))
        try fm.removeItem(at:record)

        // A Mac that installs updates by itself restarts at night. The player is told which switch does it.
        precondition(Suspend.restartRisk(["AutomaticallyInstallMacOSUpdates":1,"CriticalUpdateInstall":1]) == "Install macOS updates")
        precondition(Suspend.restartRisk(["AutomaticallyInstallMacOSUpdates":0,"CriticalUpdateInstall":true]) == "Install Security Responses and system files")
        precondition(Suspend.restartRisk(["AutomaticDownload":1]) == nil && Suspend.restartRisk([:]) == nil && Suspend.restartRisk(nil) == nil)
        precondition(Suspend.warning(nil) == nil && Suspend.warning("Install macOS updates")?.contains("“Install macOS updates”") == true)
        // Quit by the player leaves the game suspended. A restart or a logout is refused.
        precondition(!Suspend.endsSession(nil) && !Suspend.endsSession(0) && Suspend.endsSession(0x7265_7374) && Suspend.endsSession(0x6C6F_676F) && Suspend.endsSession(0x7368_7574))

        // The window leaves before the processes are stopped, and a window that will not leave holds nothing up for long.
        var clock = Date(timeIntervalSince1970:0), events = [String](), polls = 0
        func tried(hides: Bool?,after: Int) -> (Suspend.Window,TimeInterval) {
            clock = Date(timeIntervalSince1970:0); events = []; polls = 0
            let (when,window) = Suspend.hideThenStop(hide:hides.map { answer in { () -> Bool in events.append("hide"); return answer } },
                                                     hidden:{ polls += 1; events.append("look"); return polls > after },
                                                     now:{ clock },sleep:{ clock.addTimeInterval($0) },stop:{ events.append("stop"); return clock.timeIntervalSince1970 })
            precondition(events.last == "stop" && events.filter { $0 == "stop" }.count == 1 && events.first != "look")
            return (window,when)
        }
        var (window,when) = tried(hides:true,after:3)
        precondition(window == .hidden && events == ["hide","look","look","look","look","stop"] && when > 0.39 && when < 0.5)
        (window,when) = tried(hides:true,after:20)
        precondition(window == .hidden && when > 1 && when < 1.3)
        (window,when) = tried(hides:true,after:.max)
        precondition(window == .late && when > 1.99 && when < 2.11)
        (window,when) = tried(hides:false,after:0)
        precondition(window == .refused && events == ["hide","stop"] && abs(when - 0.4) < 0.001)
        (window,when) = tried(hides:nil,after:0)
        precondition(window == .none && events == ["stop"] && abs(when - 0.4) < 0.001)

        // An engine that takes its own window away is waited for, and macOS is not asked to hide anything. One that stays
        // silent, or cannot answer, gets the way above, the second without a wait.
        func asked(answers: Bool,after: Int) -> (Suspend.Window?,TimeInterval,TimeInterval) {
            clock = Date(timeIntervalSince1970:0); events = []; polls = 0
            var waited = -1.0
            let (when,window) = Suspend.answerThenStop(answers:answers,heard:{ polls += 1; events.append("heard"); return polls > after },
                                                       now:{ clock },sleep:{ clock.addTimeInterval($0) },stop:{ events.append("stop"); return clock.timeIntervalSince1970 }) { time in
                waited = time
                return Suspend.hideThenStop(hide:{ events.append("hide"); return true },hidden:{ events.append("look"); return true },least:max(0,0.4 - time),
                                            now:{ clock },sleep:{ clock.addTimeInterval($0) },stop:{ events.append("stop"); return clock.timeIntervalSince1970 })
            }
            precondition(events.last == "stop" && events.filter { $0 == "stop" }.count == 1)
            return (window,when,waited)
        }
        var (taken,stoppedAt,waited) = asked(answers:true,after:15)
        precondition(taken == nil && waited < 0 && !events.contains("hide") && !events.contains("look") && events.dropLast().allSatisfy { $0 == "heard" }
                     && stoppedAt > 0.29 && stoppedAt < 0.4)
        (taken,stoppedAt,waited) = asked(answers:true,after:0)
        precondition(taken == nil && events == ["heard","stop"] && stoppedAt < 0.1)
        (taken,stoppedAt,waited) = asked(answers:true,after:.max)
        precondition(taken == .hidden && waited > 1.99 && waited < 2.05 && Array(events.suffix(3)) == ["hide","look","stop"] && events.dropLast(3).allSatisfy { $0 == "heard" }
                     && stoppedAt > 2.1 && stoppedAt < 2.3)
        (taken,stoppedAt,waited) = asked(answers:false,after:0)
        precondition(taken == .hidden && waited == 0 && events == ["hide","look","stop"] && stoppedAt > 0.39 && stoppedAt < 0.5)
        // What the engine said goes from the thread that reads it to the one that waits.
        let word = Suspend.Answer()
        precondition(!word.value); word.value = true; precondition(word.value)
        // Which engine can: its built program names the setting.
        let able = root.appendingPathComponent("Able engine"), built = able.appendingPathComponent("target/x86_64-pc-windows-gnullvm/release")
        try fm.createDirectory(at:built,withIntermediateDirectories:true)
        precondition(!Suspend.answers(engine:able.path) && !Suspend.answers(engine:""))
        try Data("MZ\u{0}SILVEX_HOLD\u{0}other".utf8).write(to:built.appendingPathComponent("silvex.exe"))
        precondition(!Suspend.answers(engine:able.path))
        try (Data("MZ\u{0}".utf8) + Data(count:70_000) + Data("SILVEX_HOLD_WINDOW\u{0}".utf8)).write(to:built.appendingPathComponent("silvex.exe"))
        precondition(Suspend.answers(engine:able.path))
        // The record says who took the window, for the Silvex that finds the game later. One of an earlier Silvex says nothing.
        let taking = try JSONEncoder().encode(Suspend.Held(launcher:1,since:Date(timeIntervalSince1970:0),pids:[],root:nil,byEngine:true))
        let earlier = try JSONDecoder().decode(Suspend.Held.self,from:Data(#"{"launcher":1,"since":0,"pids":[]}"#.utf8))
        let later = try JSONDecoder().decode(Suspend.Held.self,from:taking)
        precondition(later.byEngine == true && earlier.byEngine == nil)

        // What a game says is kept in a file: read as it comes, with the game's own end and exit code.
        let script = root.appendingPathComponent("says.zsh"), out = root.appendingPathComponent("Session test.out")
        try Data("print one; print -u2 two; sleep 0.3; print three; exit ${1:-0}\n".utf8).write(to:script)
        var said = [String]()
        try Session.run(Job(script:script,arguments:[],environment:[:]),kept:out,output:{ said.append($0) },sample:{ _ in })
        precondition(said == ["one","two","three"] && (try? String(contentsOf:out,encoding:.utf8)) == "one\ntwo\nthree\n")
        said = []
        do { try Session.run(Job(script:script,arguments:["3"],environment:[:]),kept:out,output:{ said.append($0) },sample:{ _ in }); fatalError("An exit code was lost") } catch { }
        precondition(said == ["one","two","three"] && (try? String(contentsOf:out,encoding:.utf8)) == "one\ntwo\nthree\n")

        // Silvex quits while its game is suspended. As macOS starts apps: in a session of its own, with nobody above it there.
        // The game stays, stopped, and what it writes to has no end that could close.
        let quits = root.appendingPathComponent("quits.pl"), number = root.appendingPathComponent("writer.pid")
        try Data(#"""
        use POSIX;
        my $silvex = fork();
        if ($silvex) { waitpid($silvex,0); exit($? >> 8); }
        POSIX::setsid() > 0 or exit(3);
        my $game = fork();
        if (!$game) {
            open(STDIN,'<','/dev/null'); open(STDOUT,'>',$ARGV[0]); open(STDERR,'>&STDOUT');
            exec('/bin/bash','-c','i=0; while :; do i=$((i+1)); echo "line $i"; sleep 0.05; done');
        }
        select(undef,undef,undef,0.6);
        kill('STOP',$game);
        select(undef,undef,undef,0.2);
        open(my $file,'>',$ARGV[1]); print $file $game; close($file);
        exit(0);
        """#.utf8).write(to:quits)
        let silvex = try start("/usr/bin/perl",[quits.path,out.path,number.path],in:root)
        silvex.waitUntilExit()
        guard silvex.terminationStatus == 0, let writer = pid_t(try String(contentsOf:number,encoding:.utf8)), let began = Running.started(writer) else { fatalError("No stand-in for a game") }
        defer { kill(writer,SIGKILL) }
        usleep(700_000)
        func written() -> Int { ((try? String(contentsOf:out,encoding:.utf8)) ?? "").split(separator:"\n").count }
        let before = written()
        usleep(300_000)
        precondition(Suspend.isStopped(writer) && before > 3 && written() == before)
        // The next Silvex takes it on: it reads on where the game goes on, loses no line and reads none twice, and sees its end.
        let first = Suspend.Held.One(pid:writer,started:began.timeIntervalSince1970)
        let found = Suspend.Held(launcher:silvex.processIdentifier,since:Date(),pids:[first],root:first)
        try JSONEncoder().encode(found).write(to:record,options:.atomic)
        precondition(Suspend.left(record:record) == .held(found,stopped:true))
        let size = ((try fm.attributesOfItem(atPath:out.path))[.size] as? NSNumber)?.uint64Value ?? 0
        let lock = NSLock(), over = DispatchSemaphore(value:0)
        var heard = [String]()
        DispatchQueue.global().async {
            Session.adopt(out,from:size,alive:{ Suspend.same(first) },output:{ line in lock.withLock { heard.append(line) } }) { _ in }
            over.signal()
        }
        usleep(400_000)
        precondition(lock.withLock { heard.isEmpty } && Suspend.resume(record:record) == 1)
        precondition(wait { lock.withLock { heard.count >= 8 } })
        kill(writer,SIGKILL)
        precondition(over.wait(timeout:.now()+6) == .success)
        let all = lock.withLock { heard }
        precondition(all.enumerated().allSatisfy { $0.element == "line \(before + 1 + $0.offset)" },"\(before): \(all.prefix(3))")
        precondition(Suspend.left(record:record) == .nothing)
        print("PASS · a game is suspended and resumed whole, its window first, and found again by the next Silvex or known to be gone")
    }
    static func longSessionTests() {
        var g = Graphics(preset:7,output:.full)
        precondition(!g.longSession && g.environment["SVX_METALFX_FG_FILL"] == nil)
        g.playLong(true)
        precondition(g.longSession && g.custom)
        let env = g.environment
        precondition(env["SILVEX_SCALE"] == "45" && env["SILVEX_DRAW"] == "35" && env["SILVEX_TRAFFIC"] == "15" && env["SILVEX_CROWD"] == "15")
        precondition(env["SILVEX_STEADY_EDGES"] == nil && env["SILVEX_SMOOTH_LIGHT"] == nil && env["SILVEX_SMOOTH_GLASS"] == nil)
        g.playLong(false)
        precondition(g == Graphics(preset:7,output:.full))
        g.generate(4); g.fillScreen = false
        precondition(g.environment["SVX_METALFX_FG_FILL"] == "0" && !g.fills)
        g.generate(2)
        precondition(g.environment["SVX_METALFX_FG_FILL"] == nil)
        print("PASS · long session and screen filling reach the engine, and go back")
    }
    @MainActor static func installTests(_ root: URL) throws {
        let home = root.appendingPathComponent("Test User")
        func misplaced(_ path: String) -> Bool { AppInstall.isMisplaced(URL(fileURLWithPath:path),home:home) }
        precondition(misplaced(home.path + "/Downloads/Silvex.app"))
        precondition(misplaced("/private/var/folders/x/AppTranslocation/test/d/Silvex.app"))
        precondition(!misplaced("/Applications/Silvex.app"))
        precondition(!misplaced(home.path + "/Applications/Silvex.app"))
        precondition(!misplaced("/Volumes/No Such Disk/Silvex.app"))
        let toolkit = root.appendingPathComponent("toolkit.dmg")
        precondition(FileManager.default.createFile(atPath:toolkit.path,contents:Data()))
        for packed in [false,true] {
            precondition(!Installer.missing(toolkit:toolkit,packed:packed).contains(.toolkit))
            precondition(Installer.missing(toolkit:toolkit,packed:packed).isSubset(of:Installer.missing(toolkit:nil,packed:packed)))
        }
        precondition(Installer.missing(toolkit:nil,packed:true).isSubset(of:Set(Installer.steps(packed:true))))
        try packedTests()
        try reasonTests()
        try ownEngineTests()
        try languageTests()
        try guideTests()
        try activityTests()
        try earlierTests(root)
        try storageTests(root)
        print("PASS · opening from Downloads or a translocated copy asks for a move to Applications")
    }
    static func storageTests(_ root: URL) throws {
        let storageRoot = root.appendingPathComponent("bottles-storage-test", isDirectory: true)
        let oldJSON = #"{"id":"11111111-1111-1111-1111-111111111111","name":"Legacy","engineID":"silvex-builtin","renderer":"wined3d","sync":"msync","env":{},"programs":[],"createdAt":0}"#
        let decoded = try JSONDecoder().decode(Bottle.self, from: Data(oldJSON.utf8))
        precondition(decoded.drives == nil)
        // Reserved and invalid letters must be rejected.
        for bad in ["A", "B", "C", "Z", "DD", "1", ""] {
            var rejected = false
            do { _ = try BottleStorage.validate(letter: bad, label: "Games", kind: .folder, sizeGB: 5, usedLetters: ["C", "Z"], hostFreeBytes: 20 * 1_073_741_824) }
            catch { rejected = true }
            precondition(rejected, "Should reject drive letter \(bad)")
        }
        // Oversized sparsebundle must be rejected (reserving 2 GB for macOS).
        var overRejected = false
        do { _ = try BottleStorage.validate(letter: "D", label: "Games", kind: .sparsebundle, sizeGB: 19, usedLetters: ["C", "Z"], hostFreeBytes: 20 * 1_073_741_824) }
        catch { overRejected = true }
        precondition(overRejected)
        // Folder drive provisioning + dosdevices link + safe removal.
        let prefix = BottleRunner.prefixURL(for: decoded, root: storageRoot)
        let dDrive = try BottleStorage.provision(bottle: decoded, letter: "d", label: "Apps", kind: .folder, sizeGB: 5, root: storageRoot)
        precondition(dDrive.normalizedLetter == "D" && FileManager.default.fileExists(atPath: dDrive.path))
        let dLink = prefix.appendingPathComponent("dosdevices/d:")
        precondition((try? FileManager.default.destinationOfSymbolicLink(atPath: dLink.path)) == dDrive.path)
        precondition(BottleStorage.isOwned(drive: dDrive, bottleID: decoded.id, root: storageRoot))
        try BottleStorage.remove(drive: dDrive, bottleID: decoded.id, in: prefix, deleteFiles: true, root: storageRoot)
        precondition(!FileManager.default.fileExists(atPath: dDrive.path))
        // Custom external folder must never be deleted even when deleteFiles is true.
        let extParent = root.appendingPathComponent("external-games", isDirectory: true)
        try FileManager.default.createDirectory(at: extParent, withIntermediateDirectories: true)
        let fDrive = try BottleStorage.provision(bottle: decoded, letter: "F", label: "External", kind: .folder, sizeGB: 10, customParent: extParent, root: storageRoot)
        precondition(!BottleStorage.isOwned(drive: fDrive, bottleID: decoded.id, root: storageRoot))
        try BottleStorage.remove(drive: fDrive, bottleID: decoded.id, in: prefix, deleteFiles: true, root: storageRoot)
        precondition(FileManager.default.fileExists(atPath: fDrive.path), "Custom folder must remain intact")
        // Real 1 GB APFS sparsebundle create -> mount -> verify -> unmount -> ensureMounted -> remove.
        let eDrive = try BottleStorage.provision(bottle: decoded, letter: "E", label: "Games", kind: .sparsebundle, sizeGB: 1, root: storageRoot)
        precondition(BottleStorage.isMounted(drive: eDrive, bottleID: decoded.id, root: storageRoot))
        let eLink = prefix.appendingPathComponent("dosdevices/e:")
        precondition(FileManager.default.fileExists(atPath: eLink.path))
        try BottleStorage.unmount(drive: eDrive, bottleID: decoded.id, root: storageRoot)
        precondition(!BottleStorage.isMounted(drive: eDrive, bottleID: decoded.id, root: storageRoot))
        try BottleStorage.ensureMounted(drives: [eDrive], bottleID: decoded.id, in: prefix, root: storageRoot)
        precondition(BottleStorage.isMounted(drive: eDrive, bottleID: decoded.id, root: storageRoot))
        try BottleStorage.remove(drive: eDrive, bottleID: decoded.id, in: prefix, deleteFiles: true, root: storageRoot)
        precondition(!FileManager.default.fileExists(atPath: eDrive.path))
        // Native WineBus user.reg __CX_UNIX_* sync test.
        let regURL = prefix.appendingPathComponent("user.reg")
        try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: true)
        try "WINE REGISTRY Version 2\n\n[Environment] 1\n\"OLD\"=\"1\"\n".write(to: regURL, atomically: true, encoding: .utf8)
        BottleRunner.syncWineBusUserReg(prefix: prefix, env: [
            "SDL_JOYSTICK_HIDAPI_PS5": "1",
            "SDL_GAMECONTROLLER_USE_BUTTON_LABELS": "0",
            "SVX_SDL_REPORT_MS": "4"
        ])
        let regAfter = try String(contentsOf: regURL, encoding: .utf8)
        precondition(regAfter.contains("\"__CX_UNIX_SDL_JOYSTICK_HIDAPI_PS5\"=\"1\""))
        precondition(regAfter.contains("\"__CX_UNIX_SDL_GAMECONTROLLER_USE_BUTTON_LABELS\"=\"0\""))
        precondition(regAfter.contains("\"__CX_UNIX_SVX_SDL_REPORT_MS\"=\"4\""))
        // Opt-in runtime shim staging: replaces Wine builtin DLLs, preserves user DLLs, restores on disable.
        let fakeEng = storageRoot.appendingPathComponent("fake-eng", isDirectory: true)
        let wineWin64 = fakeEng.appendingPathComponent("target/wine-cx/lib/wine/x86_64-windows", isDirectory: true)
        let int2eDir = fakeEng.appendingPathComponent("target/shims/int2e-shim", isDirectory: true)
        let nvapiDir = fakeEng.appendingPathComponent("target/shims/nvapi-shim", isDirectory: true)
        let sys32 = prefix.appendingPathComponent("drive_c/windows/system32", isDirectory: true)
        for d in [wineWin64, int2eDir, nvapiDir, sys32] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        var builtinBytes = Data(repeating: 0, count: 0x80)
        builtinBytes.replaceSubrange(0x40..<0x50, with: Data("Wine builtin DLL".utf8))
        let int2eBytes = Data("MZsilvex-int2e: shim".utf8)
        let nvapiBytes = Data("MZSVX_NVAPI_DRIVER shim".utf8)
        let userBytes = Data(repeating: 0x41, count: 0x80)
        try builtinBytes.write(to: wineWin64.appendingPathComponent("version.dll"))
        try builtinBytes.write(to: wineWin64.appendingPathComponent("nvapi64.dll"))
        try int2eBytes.write(to: int2eDir.appendingPathComponent("version.dll"))
        try nvapiBytes.write(to: nvapiDir.appendingPathComponent("nvapi64.dll"))
        try builtinBytes.write(to: sys32.appendingPathComponent("version.dll"))
        try builtinBytes.write(to: sys32.appendingPathComponent("nvapi64.dll"))
        let manifest = EngineManifest(id: "fake", displayName: "Fake", arch: "x86_64", minMacOS: "14.0", components: [:])
        let instEng = InstalledBottleEngine(manifest: manifest, root: fakeEng, isBuiltInSilvex: true)
        var shimBottle = Bottle(name: "Shim", engineID: "fake", renderer: .d3dmetal, sync: .msync)
        shimBottle.int2eShim = true
        shimBottle.nvapiVersionShim = true
        var shimEnv = [String: String]()
        BottleRunner.stageOptionalShims(bottle: shimBottle, renderer: .d3dmetal, engine: instEng, prefix: prefix, env: &shimEnv)
        let stagedVer = try Data(contentsOf: sys32.appendingPathComponent("version.dll"))
        let stagedNv64 = try Data(contentsOf: sys32.appendingPathComponent("nvapi64.dll"))
        let stagedNvAlias = try Data(contentsOf: sys32.appendingPathComponent("nvapi.dll"))
        precondition(stagedVer == int2eBytes)
        precondition(stagedNv64 == nvapiBytes)
        precondition(stagedNvAlias == builtinBytes)
        precondition(shimEnv["WINEDLLOVERRIDES"] == "version=n,b;nvapi64=n,b")
        // Disabling restores builtin copies and removes our nvapi.dll alias.
        shimBottle.int2eShim = false
        shimBottle.nvapiVersionShim = false
        shimEnv = [:]
        BottleRunner.stageOptionalShims(bottle: shimBottle, renderer: .d3dmetal, engine: instEng, prefix: prefix, env: &shimEnv)
        let restoredVer = try Data(contentsOf: sys32.appendingPathComponent("version.dll"))
        let restoredNv64 = try Data(contentsOf: sys32.appendingPathComponent("nvapi64.dll"))
        precondition(restoredVer == builtinBytes)
        precondition(restoredNv64 == builtinBytes)
        precondition(!FileManager.default.fileExists(atPath: sys32.appendingPathComponent("nvapi.dll").path))
        precondition(shimEnv["WINEDLLOVERRIDES"] == nil)
        // A user-supplied version.dll is never overwritten and does not get forced native override.
        try userBytes.write(to: sys32.appendingPathComponent("version.dll"))
        shimBottle.int2eShim = true
        BottleRunner.stageOptionalShims(bottle: shimBottle, renderer: .d3dmetal, engine: instEng, prefix: prefix, env: &shimEnv)
        let preservedVer = try Data(contentsOf: sys32.appendingPathComponent("version.dll"))
        precondition(preservedVer == userBytes)
        precondition(shimEnv["WINEDLLOVERRIDES"] == nil)
        // D3D12 fallback stub staging + restore + DLL override merging + virtual desktop + preset + Game Mode wrapper.
        let d12Dir = fakeEng.appendingPathComponent("target/shims/d3d12-stub", isDirectory: true)
        try FileManager.default.createDirectory(at: d12Dir, withIntermediateDirectories: true)
        let d12Bytes = Data("MZsilvex-d3d12-stub".utf8)
        try d12Bytes.write(to: d12Dir.appendingPathComponent("d3d12.dll"))
        try builtinBytes.write(to: wineWin64.appendingPathComponent("d3d12.dll"))
        try builtinBytes.write(to: sys32.appendingPathComponent("d3d12.dll"))
        var advBottle = Bottle(name: "Adv Test", engineID: "fake", renderer: .d3dmetal, sync: .msync)
        advBottle.applyPreset(.maxFPS, availableRenderers: [.d3dmetal, .wined3d])
        precondition(advBottle.metalFX == true && advBottle.metal4 == true && advBottle.gameMode == true && advBottle.nvapiVersionShim == true)
        advBottle.d3d12Stub = true
        advBottle.virtualDesktop = "1280x720"
        advBottle.maxFPS = 120
        advBottle.dxr = true
        advBottle.metalHUD = true
        advBottle.dllOverrides = "dinput8=n,b;version=b"
        var d12Env = ["WINEDLLOVERRIDES": "mscoree,mshtml="]
        BottleRunner.stageOptionalShims(bottle: advBottle, renderer: .d3dmetal, engine: instEng, prefix: prefix, env: &d12Env)
        let stagedD12 = try Data(contentsOf: sys32.appendingPathComponent("d3d12.dll"))
        precondition(stagedD12 == d12Bytes)
        precondition(d12Env["WINEDLLOVERRIDES"]?.contains("d3d12=n,b") == true)
        advBottle.d3d12Stub = false
        d12Env = [:]
        BottleRunner.stageOptionalShims(bottle: advBottle, renderer: .d3dmetal, engine: instEng, prefix: prefix, env: &d12Env)
        let restoredD12 = try Data(contentsOf: sys32.appendingPathComponent("d3d12.dll"))
        precondition(restoredD12 == builtinBytes)
        // DLL override merge deduplicates keys with `extra` winning.
        let merged = BottleRunner.mergeDllOverrides(base: "version,dinput8=b;mscoree=", extra: "version=n,b")
        precondition(merged == "version=n,b;dinput8=b;mscoree=")
        // Virtual desktop wraps game exes but skips Wine utilities.
        precondition(BottleRunner.wrapVirtualDesktop(arguments: ["C:\\game.exe"], desktop: "1920x1080") == ["explorer", "/desktop=Silvex,1920x1080", "C:\\game.exe"])
        precondition(BottleRunner.wrapVirtualDesktop(arguments: ["winecfg"], desktop: "1920x1080") == ["winecfg"])
        // Argument splitter handles quoted paths.
        precondition(BottlesModel.splitArguments("-dx11 -name \"My Game\" 'two words'") == ["-dx11", "-name", "My Game", "two words"])
        // Game Mode `.app` wrapper builder links x86_64-unix and writes LSSupportsGameMode plist.
        let fakeUnix = fakeEng.appendingPathComponent("target/wine-cx/lib/wine/x86_64-unix", isDirectory: true)
        let fakeBin = fakeEng.appendingPathComponent("target/wine-cx/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeUnix, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fakeBin, withIntermediateDirectories: true)
        let fakeLoader = fakeUnix.appendingPathComponent("wine")
        try "#!/bin/sh\n".write(to: fakeLoader, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeLoader.path)
        try Data("so".utf8).write(to: fakeUnix.appendingPathComponent("ntdll.so"))
        let fakeWineBin = fakeBin.appendingPathComponent("wine")
        try "#!/bin/sh\n".write(to: fakeWineBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeWineBin.path)
        let wrapped = BottleGameApp.ensureGameModeLoader(for: fakeWineBin, name: "Unit/Game?", root: storageRoot)
        precondition(wrapped.path.contains("GameApps/Unit-Game-.app/Contents/MacOS/wine"))
        let plist = try String(contentsOf: wrapped.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist"), encoding: .utf8)
        precondition(plist.contains("<key>LSSupportsGameMode</key><true/>"))
        precondition(plist.contains(BottleGameApp.bundleIdentifier))
        // Diagnostics produces a structured non-empty report.
        let report = BottleDiagnostics.run(bottle: advBottle, engine: instEng, root: storageRoot)
        precondition(report.formattedText.contains("Silvex Engine Diagnostics"))
        precondition(report.formattedText.contains("Runtime shims"))
        print("PASS · bottle storage allotment: validation, folder drives, custom safety, APFS sparsebundle")
    }
}
