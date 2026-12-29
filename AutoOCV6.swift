import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreSpotlight

@main struct AutoOCApp: App {
    var body: some Scene {
        WindowGroup("AutoOC — EFI Assistant") {
            ContentView().frame(minWidth: 640, minHeight: 460)
        }.windowStyle(.titleBar)
    }
}
struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("uiLanguage") private var language="auto"
    @State private var currentSystemLanguage=Locale.preferredLanguages.first ?? "ru"
    @State private var reportWindow:NSWindow?
    @State private var reportOK=true
    @State private var efi: URL?
    @State private var out: URL?
    @State private var kexts: [URL] = []
    @State private var amls: [URL] = []
    @State private var dpPath=""
    @State private var dpKey=""
    @State private var dpType="Data"
    @State private var dpValue=""
    @State private var log = "Выберите папку EFI. Затем добавьте кексты/SSDT и нажмите «Проверить»."
    @State private var busy=false
    @State private var confirmation=false
    @State private var ready=false
    @State private var lastResult: URL?
    @State private var catalog: URL?
    @State private var activeTab="efi"
    @StateObject private var swipeState=AutoOCSwipeState()
    @State private var toolName="gfxutil"
    @State private var kextDownload="Lilu"
    var body: some View {
        VStack(spacing:4) {
            HStack(alignment:.center) {
                V6Icon()
                VStack(alignment:.leading,spacing:3) {
                    Text("AutoOC").font(.system(size:29,weight:.bold))
                    Text("Universal 2 • 1.0").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                SearchV6View(selected:$activeTab)
                LanguagePickerV6(selection:$language,currentSystemLanguage:currentSystemLanguage)
            }.modifier(TahoeGlassHeader()).padding(.horizontal,18).padding(.top,12)
            TabView(selection:$activeTab) {
                mainPanel.tabItem{Label("EFI",systemImage:"folder")}.tag("efi")
                ScrollView {VStack(alignment:.leading,spacing:8) {
                    HardwareV6View(addKext:{u in kexts=Array(Set(kexts+[u])).sorted{$0.path<$1.path};changed()},onReport:{text,ok in log=text;reportOK=ok;showReport(text,ok)})
                    Button("Подобрать из папки кекстов"){chooseDir{catalog=$0;run("hardware")}}
                    Text("Совместимые кандидаты из выбранной папки добавляются в список ниже. Программа не выбирает конфликтующие варианты.").font(.caption).foregroundStyle(.secondary)
                    Button("Проверить GPU / Metal / OpenCL / Vulkan / DirectX"){run("graphics")}
                }.padding(16).frame(maxWidth:1000,alignment:.leading).frame(maxWidth:.infinity)}
                    .tabItem{Label("Устройства",systemImage:"cpu")}.tag("hardware")
                ScrollView {DownloadsV6View().padding(16).frame(maxWidth:1000).frame(maxWidth:.infinity)}
                    .tabItem{Label("Загрузки",systemImage:"arrow.down.circle")}.tag("downloads")
                ScrollView {AdvancedV6View(initialEFI:efi).frame(maxWidth:1000).frame(maxWidth:.infinity)}
                    .tabItem{Label("Расширенные",systemImage:"slider.horizontal.3")}.tag("advanced")
                ScrollView {DisksV6View(onEFI:{u in efi=u;changed();activeTab="efi"}).frame(maxWidth:1000).frame(maxWidth:.infinity)}
                    .tabItem{Label("Диски",systemImage:"externaldrive")}.tag("disks")
                ScrollView {SleepV1View().frame(maxWidth:1000).frame(maxWidth:.infinity)}.tabItem{Label("Сон",systemImage:"moon.zzz")}.tag("sleep")
                ScrollView {StressV1View(onReport:{text,ok in log=text;reportOK=ok;showReport(text,ok)}).frame(maxWidth:1000).frame(maxWidth:.infinity)}.tabItem{Label("Стресс-тесты",systemImage:"gauge.with.dots.needle.67percent")}.tag("stress")
                AboutV6View().tabItem{Label("О программе",systemImage:"info.circle")}.tag("about")
            }
        }
        .environment(\.locale,Locale(identifier:effectiveLanguage))
        .onReceive(NotificationCenter.default.publisher(for:NSLocale.currentLocaleDidChangeNotification)){_ in currentSystemLanguage=Locale.preferredLanguages.first ?? "ru"}
        .onAppear {syncIcon();AutoOCSpotlight.register();swipeState.install {direction in
            let tabs=["efi","hardware","downloads","advanced","disks","sleep","stress","about"]
            if let i=tabs.firstIndex(of:activeTab) {activeTab=tabs[min(max(0,i+direction),tabs.count-1)]}
        }}
        .onChange(of:colorScheme){syncIcon()}
        .onContinueUserActivity(CSSearchableItemActionType){activity in
            if let id=activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,id.hasPrefix("autooc."){activeTab=String(id.dropFirst(7))}
        }
    }
    var mainPanel:some View {
        ScrollView(.vertical) {
        VStack(alignment:.leading,spacing:15) {
            GroupBox("1. Исходная EFI и папка результата") {
                VStack(alignment: .leading, spacing: 8){
                    HStack { Button("Выбрать EFI") { chooseDir { efi=$0; changed() } }; Text(efi?.path ?? tr("Не выбрана")).lineLimit(1).truncationMode(.middle) }
                    HStack { Button("Куда сохранить") { chooseDir { out=$0; changed() } }; Text(out?.path ?? tr("Не выбрана")).lineLimit(1).truncationMode(.middle) }
                    Text("Оригинальная папка не изменяется. Результат — новая отдельная EFI.").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
            }
            VStack(alignment:.leading,spacing:12) {
                GroupBox("2. Kexts") {
                    VStack(alignment:.leading,spacing:6) {
                        HStack { Button("Добавить кексты") { chooseFiles(ext:"kext"){ kexts = Array(Set(kexts + $0)).sorted{$0.path<$1.path}; changed() } }; Button("Очистить"){kexts=[]; changed()}.disabled(kexts.isEmpty) }
                        Text(kexts.map{$0.lastPathComponent}.joined(separator:", ")).font(.caption.monospaced()).frame(maxWidth:.infinity,alignment:.leading)
                        Text("Автоматически учитываются зависимости и вложенные PlugIns.").font(.caption).foregroundStyle(.secondary)
                    }.padding(4)
                }
                GroupBox("3. ACPI") {
                    VStack(alignment:.leading,spacing:6) {
                        HStack { Button("Добавить SSDT") { chooseFiles(ext:"aml"){amls=Array(Set(amls+$0)).sorted{$0.path<$1.path}; changed()} }; Button("Очистить"){amls=[]; changed()}.disabled(amls.isEmpty) }
                        Text(amls.map{$0.lastPathComponent}.joined(separator:", ")).font(.caption.monospaced()).frame(maxWidth:.infinity,alignment:.leading)
                        Text("Проверяется заголовок и контрольная сумма AML.").font(.caption).foregroundStyle(.secondary)
                    }.padding(4)
                }
            }
            GroupBox("4. PCI / DeviceProperties (необязательно)") {
                VStack(alignment:.leading,spacing:8) {
                    HStack { Button("Устройства"){activeTab="hardware"}; Text("Путь устройства введите только если он проверен.").font(.caption).foregroundStyle(.secondary) }
                    TextField("PciRoot(0x0)/Pci(0x1,0x0)/Pci(0x0,0x0)",text:$dpPath).onChange(of:dpPath){ changed() }
                    HStack { TextField("Имя свойства",text:$dpKey).onChange(of:dpKey){ changed() }
                        Picker("Тип",selection:$dpType){ForEach(["Data","String","Number","Boolean"],id:\.self){Text($0)}}.frame(width:140).onChange(of:dpType){ changed() }
                        TextField("Значение",text:$dpValue).onChange(of:dpValue){ changed() }
                    }
                }.padding(4)
            }
            GroupBox("Диагностика графики") {
                VStack(alignment:.leading,spacing:6) {
                    Button("Проверить GPU / Metal / OpenCL / Vulkan / DirectX"){run("graphics")}
                    Text("Короткий Metal compute-тест на доступных GPU, обнаружение других API. Не запускает игры и не меняет драйверы.").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
            }
            HStack {
                Button("Проверить"){run("preview")}.disabled(efi==nil || busy)
                Button("Создать копию EFI"){confirmation=true}.buttonStyle(.borderedProminent).disabled(efi==nil || out==nil || busy || !ready)
                if let p=lastResult { Button("Открыть результат"){NSWorkspace.shared.open(p)} }
                Spacer()
                if busy { ProgressView().controlSize(.small); Text("Работаю…").font(.caption) }
            }
            HStack{Text("Отчёт").font(.headline);Spacer();Button("Открыть отчёт"){showReport(log,reportOK)}}
            Text(tr(log)).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(12)
                .background(.quaternary,in:RoundedRectangle(cornerRadius:9))
            Button("Открыть папку журналов"){NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/AutoOC"))}
        }.frame(maxWidth:1000,alignment:.leading).padding(22).frame(maxWidth:.infinity,alignment:.center)
        }.scrollIndicators(.visible)
        .alert("Создать новую копию EFI?",isPresented:$confirmation) {
            Button("Отмена",role:.cancel){}
            Button("Создать"){run("build")}
        } message: {Text("Существующая EFI и внутренние диски не меняются. Перед загрузкой проверьте новую копию подходящим ocvalidate.")}
        .disabled(busy)

    }
    var effectiveLanguage:String {
        _ = currentSystemLanguage
        return LanguageV6.effective(language, preferred:Locale.preferredLanguages)
    }
    func tr(_ value:String)->String {LanguageV6.tr(value, code:effectiveLanguage)}
    func showReport(_ msg:String,_ ok:Bool) {
        reportWindow?.close()
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:740,height:580),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        w.title=tr("Результаты AutoOC");w.isReleasedWhenClosed=false
        w.contentViewController=NSHostingController(rootView:ReportWindowView(report:msg,successful:ok,lang:effectiveLanguage))
        reportWindow=w;w.center();w.makeKeyAndOrderFront(nil)
    }
    func syncIcon() {
        let n=colorScheme == .dark ? "icon-v6-dark":"icon"
        if let u=Bundle.main.url(forResource:n,withExtension:"png"),let im=NSImage(contentsOf:u){NSApp.applicationIconImage=im}
    }
    func changed(){ready=false;lastResult=nil}
    func chooseDir(_ handler:(URL)->Void){
        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.allowsMultipleSelection=false
        if p.runModal() == .OK,let u=p.url {handler(u)}
    }
    func chooseFiles(ext:String,_ handler:([URL])->Void) {
        let p=NSOpenPanel();p.canChooseDirectories=false;p.canChooseFiles=true;p.allowsMultipleSelection=true
        p.treatsFilePackagesAsDirectories=false
        if let t=UTType(filenameExtension:ext){p.allowedContentTypes=[t]}
        if p.runModal() == .OK{handler(p.urls.filter{$0.pathExtension.lowercased()==ext})}
    }
    func run(_ op:String,downloadName:String?=nil){
        guard !busy else{return}
        #if arch(arm64)
        if op == "hardware" {
            log="Apple Silicon: подбор Intel-кекстов для текущего Mac не применяется. Используйте раздел «Устройства» или редактирование копии EFI для другого компьютера."
            reportOK=false;showReport(log,false);return
        }
        #endif
        guard let script=Bundle.main.url(forResource:"autooc_core",withExtension:"py") else {log="Нет движка AutoOC.";return}
        var args=[script.path,op]
        if op == "graphics" { }
        else if op == "hardware" { if let c=catalog{args += ["--catalog",c.path]} }
        else if op == "download" { args += ["--tool",downloadName ?? toolName,"--out",out?.path ?? ""] }
        else {
            args += ["--efi",efi?.path ?? "","--out",out?.path ?? ""]
            for u in kexts{args += ["--kext",u.path]}
            for u in amls{args += ["--aml",u.path]}
            args += ["--path",dpPath,"--key",dpKey,"--type",dpType,"--value",dpValue]
        }
        let finalArgs=args
        busy=true;log=tr("Проверяю…")
        DispatchQueue.global(qos:.userInitiated).async {
            let process=Process(), pipe=Pipe()
            process.executableURL=URL(fileURLWithPath:"/usr/bin/python3");process.arguments=finalArgs
            process.standardOutput=pipe;process.standardError=pipe
            var msg="",ok=false,created:URL?,selected:[URL]=[]
            do {
                try process.run()
                let data=pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                msg=String(decoding:data,as:UTF8.self);ok=process.terminationStatus==0
                if ok, let json=try? JSONSerialization.jsonObject(with:data) as? [String:Any] {
                    var lines:[String]=[]
                    if let p=json["output"] as? String {created=URL(fileURLWithPath:p);lines.append("Готово: "+p)}
                    if let p=json["downloaded"] as? String {lines.append("Скачано: "+p)}
                    if let items=json["selected"] as? [String] {selected=items.map{URL(fileURLWithPath:$0)};if !items.isEmpty {lines.append("Подобрано кекстов: \(items.count)")}}
                    let sections=[("actions","ИЗМЕНЕНИЯ"),("order","ПОРЯДОК KEXT"),("warnings","ПРЕДУПРЕЖДЕНИЯ"),("graphics","ГРАФИКА / API"),("recommendations","РЕКОМЕНДАЦИИ ПО КЕКСТАМ"),("pci","PCI УСТРОЙСТВА"),("acpi","ACPI")]
                    for (k,t) in sections {if let values=json[k] as? [String], !values.isEmpty {lines.append(tr(t));lines += values.map{"• "+$0}}}
                    if let note=json["note"] as? String{lines.append(note)}
                    if lines.isEmpty {lines.append("Ошибок нет. Изменения не запланированы.")}
                    msg=lines.joined(separator:"\n")
                }
            } catch {msg="Не удалось запустить Python 3. Проверьте Command Line Tools: "+error.localizedDescription}
            let logs=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/AutoOC")
            try? FileManager.default.createDirectory(at:logs,withIntermediateDirectories:true)
            try? Data((op+" — "+(ok ? "OK" : "FAIL")+"\n"+msg).utf8).write(to:logs.appendingPathComponent("AutoOC-"+UUID().uuidString+".log"),options:.atomic)
            DispatchQueue.main.async {
                if !selected.isEmpty {kexts=Array(Set(kexts+selected)).sorted{$0.path<$1.path};ready=false}
                log=msg;busy=false;reportOK=ok;showReport(msg,ok)
                if op=="preview"{ready=ok}
                if let c=created {lastResult=c}
            }
        }
    }
}

struct ReportWindowView: View {
    let report:String
    let successful:Bool
    let lang:String
    @State private var fontSize:Double=18
    @State private var saved=""
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Image(systemName:successful ? "checkmark.circle.fill":"exclamationmark.triangle.fill")
                    .font(.system(size:36)).foregroundStyle(successful ? Color.green:Color.orange)
                VStack(alignment:.leading) {
                    Text("Результаты AutoOC").font(.system(size:29,weight:.bold))
                    Text(successful ? LocalizedStringKey("Операция завершена"):LocalizedStringKey("Обнаружена ошибка")).font(.headline)
                }
                Spacer()
            }
            HStack {Text("Размер текста"); Slider(value:$fontSize,in:12...32); Text("\(Int(fontSize))").monospacedDigit()}
            ScrollView {
                Text(report).font(.system(size:fontSize,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(14)
            }.background(.quaternary,in:RoundedRectangle(cornerRadius:12))
            HStack {
                Button("Сохранить TXT"){save("txt")}
                Button("Сохранить MD"){save("md")}
                Button("Сохранить RTF"){save("rtf")}
                Spacer()
            }.buttonStyle(.borderedProminent)
            if !saved.isEmpty { Text(saved).foregroundStyle(.secondary).textSelection(.enabled) }
        }.padding(20).frame(minWidth:560,minHeight:400)
        .environment(\.locale,Locale(identifier:lang))
    }
    func save(_ ext:String) {
        let p=NSSavePanel()
        p.canCreateDirectories=true;p.nameFieldStringValue="AutoOC-report."+ext
        p.allowedContentTypes=[ext=="rtf" ? .rtf : (UTType(filenameExtension:ext) ?? .plainText)]
        guard p.runModal() == .OK, let url=p.url else{return}
        do {
            if ext=="rtf" {
                let rich=NSAttributedString(string:"AutoOC\n\n"+report,attributes:[.font:NSFont.monospacedSystemFont(ofSize:14,weight:.regular)])
                let data=try rich.data(from:NSRange(location:0,length:rich.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
                try data.write(to:url,options:.atomic)
            } else {
                let content=ext=="md" ? "# AutoOC\n\n"+report : report
                try content.write(to:url,atomically:true,encoding:.utf8)
            }
            saved="✓ "+url.path
        } catch { saved=error.localizedDescription }
    }
}
