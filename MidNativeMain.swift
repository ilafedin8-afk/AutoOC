import AppKit
import SwiftUI
import Combine
import CoreSpotlight

private enum MidL10n {
    static let base = "ru"
    static let fuller: Set<String> = ["ru","en","be","uk","pl","de"]
    static var codes: [String] {
        let d = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.resourcePath ?? "")) ?? []
        return Set(d.filter{$0.hasSuffix(".lproj")}.map{String($0.dropLast(6))}.filter{$0 != "Base"}).union(fuller).sorted()
    }
    static func match(_ identifier:String)->String? {
        let n=identifier.replacingOccurrences(of:"_",with:"-")
        let p=n.split(separator:"-").map(String.init)
        guard let f=p.first?.lowercased() else{return nil}
        if f=="zh" {
            let code=p.contains(where:{["hant","tw","hk","mo"].contains($0.lowercased())}) ? "zh-Hant":"zh-Hans"
            if codes.contains(code){return code}
        }
        let aliases=["iw":"he","in":"id","ji":"yi","no":"nb","tl":"fil","sh":"sr","mo":"ro"]
        return codes.first(where:{$0.caseInsensitiveCompare(n) == .orderedSame}) ?? codes.first(where:{$0.caseInsensitiveCompare(aliases[f] ?? f) == .orderedSame})
    }
    static func effective(_ s:String,_ preferred:[String])->String {
        if s != "auto" {return match(s) ?? base}
        return preferred.compactMap(match).first ?? base
    }
    static func tr(_ value:String,_ code:String)->String {
        let miss="__AUTOOC_MISSING__"
        if let p=Bundle.main.path(forResource:code,ofType:"lproj"),let b=Bundle(path:p){
            let t=b.localizedString(forKey:value,value:miss,table:nil)
            if t != miss{return t}
        }
        return value
    }
    static func native(_ code:String)->String {Locale(identifier:code).localizedString(forIdentifier:code) ?? code}
    static func name(_ code:String,_ inCode:String)->String {Locale(identifier:inCode).localizedString(forIdentifier:code) ?? code}
}

private struct MidLanguagePicker:View {
    @Binding var selection:String
    var code:String
    @State private var show=false
    @State private var query=""
    var matches:[String] {
        let opts=MidL10n.codes.sorted{MidL10n.native($0).localizedCaseInsensitiveCompare(MidL10n.native($1)) == .orderedAscending}
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        if q.isEmpty{return opts}
        return opts.filter { item in [item,MidL10n.native(item),MidL10n.name(item,code),MidL10n.name(item,"en"),MidL10n.name(item,"ru")].contains{$0.range(of:q,options:[.caseInsensitive,.diacriticInsensitive]) != nil} }
    }
    var body:some View {
        Button(action:{query="";show=true}) {
            HStack {Text("◎");Text(selection=="auto" ? MidL10n.tr("Автоматически",code)+" · "+MidL10n.native(code) : MidL10n.native(code))}
        }.popover(isPresented:$show) {
            VStack(alignment:.leading,spacing:9) {
                TextField(MidL10n.tr("Поиск",code),text:self.$query).textFieldStyle(RoundedBorderTextFieldStyle())
                Button(MidL10n.tr("Автоматически",code)){self.selection="auto";self.show=false}
                Divider()
                List(self.matches,id:\.self) { item in
                    Button(action:{self.selection=item;self.show=false}){
                        HStack{
                            VStack(alignment:.leading) {
                                Text(MidL10n.native(item))
                                Text(MidL10n.name(item,self.code)+" • "+item).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            if !MidL10n.fuller.contains(item){Text("◐").font(.caption)}
                            if self.selection==item {Text("✓")}
                        }.contentShape(Rectangle())
                    }.buttonStyle(PlainButtonStyle())
                }.frame(height:330)
                Text("◐ "+MidL10n.tr("Частичный перевод; остальные строки — по-русски.",self.code)).font(.caption).foregroundColor(.secondary)
            }.padding(14).frame(width:370)
        }
    }
}

private struct MidPanel<Content:View>:View {
    let title:String
    let content:Content
    init(_ title:String,@ViewBuilder content:()->Content){self.title=title;self.content=content()}
    var body:some View{
        VStack(alignment:.leading,spacing:8) {
            Text(title).font(.headline)
            content
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(RoundedRectangle(cornerRadius:8).fill(Color(NSColor.controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.secondary.opacity(0.2)))
    }
}
private struct MidSpinner:NSViewRepresentable {
    func makeNSView(context:Context)->NSProgressIndicator {
        let v=NSProgressIndicator();v.style = .spinning;v.controlSize = .small;v.startAnimation(nil);return v
    }
    func updateNSView(_ v:NSProgressIndicator,context:Context) {}
}

// Native NSTextView supports selectable reports and editable XML on 10.15.
// The enclosing SwiftUI keeps selection and edits in a Binding.
private struct MidTextArea:NSViewRepresentable {
    @Binding var text:String
    var editable:Bool=false
    var fontSize:CGFloat=13
    class Coordinator:NSObject,NSTextViewDelegate {
        var parent:MidTextArea
        init(_ p:MidTextArea){parent=p}
        func textDidChange(_ note:Notification){
            if let v=note.object as? NSTextView,parent.editable,parent.text != v.string {parent.text=v.string}
        }
    }
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeNSView(context:Context)->NSScrollView {
        let scroll=NSScrollView()
        scroll.hasVerticalScroller=true;scroll.hasHorizontalScroller=false
        scroll.autohidesScrollers=true;scroll.borderType = .bezelBorder
        let v=NSTextView(frame:NSRect(x:0,y:0,width:400,height:200))
        v.minSize=NSSize(width:0,height:0);v.maxSize=NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        v.isVerticallyResizable=true;v.isHorizontallyResizable=false
        v.autoresizingMask=[.width]
        v.textContainer?.containerSize=NSSize(width:scroll.contentSize.width,height:CGFloat.greatestFiniteMagnitude)
        v.textContainer?.widthTracksTextView=true
        v.textContainerInset=NSSize(width:8,height:8)
        v.isRichText=false;v.isAutomaticQuoteSubstitutionEnabled=false;v.isAutomaticDashSubstitutionEnabled=false
        v.isEditable=editable;v.isSelectable=true;v.allowsUndo=editable
        v.font=NSFont.monospacedSystemFont(ofSize:fontSize,weight:.regular)
        v.textColor=NSColor.textColor;v.backgroundColor=NSColor.textBackgroundColor
        v.string=text;v.delegate=context.coordinator
        scroll.documentView=v
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context){
        context.coordinator.parent=self
        guard let v=scroll.documentView as? NSTextView else{return}
        if v.string != text {v.string=text}
        v.isEditable=editable
        v.font=NSFont.monospacedSystemFont(ofSize:fontSize,weight:.regular)
    }
}

private struct MidReportView:View {
    @State var text:String
    let ok:Bool
    let lang:String
    @State private var fontSize:Double=18
    @State private var result=""
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            HStack {
                Text(ok ? "✓":"⚠").font(.system(size:32)).foregroundColor(ok ? .green:.orange)
                VStack(alignment:.leading){
                    Text(MidL10n.tr("Результаты AutoOC",lang)).font(.system(size:27,weight:.bold))
                    Text(MidL10n.tr(ok ? "Операция завершена":"Обнаружена ошибка",lang)).font(.headline)
                }
                Spacer()
            }
            HStack{Text(MidL10n.tr("Размер текста",lang));Slider(value:$fontSize,in:12...32);Text(String(Int(fontSize)))}
            MidTextArea(text:$text,fontSize:CGFloat(fontSize)).frame(minHeight:250)
            HStack {
                Button(MidL10n.tr("Сохранить TXT",lang)){save("txt")}
                Button(MidL10n.tr("Сохранить MD",lang)){save("md")}
                Button(MidL10n.tr("Сохранить RTF",lang)){save("rtf")}
                Spacer()
            }
            Text(result).foregroundColor(.secondary)
        }.padding(20).frame(minWidth:530,minHeight:400)
    }
    func save(_ ext:String){
        let p=NSSavePanel();p.canCreateDirectories=true;p.nameFieldStringValue="AutoOC-report."+ext;p.allowedFileTypes=[ext]
        guard p.runModal() == .OK,let u=p.url else{return}
        do {
            if ext=="rtf" {
                let rich=NSAttributedString(string:"AutoOC\n\n"+text,attributes:[.font:NSFont.monospacedSystemFont(ofSize:14,weight:.regular)])
                let d=try rich.data(from:NSRange(location:0,length:rich.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
                try d.write(to:u,options:.atomic)
            } else {try (ext=="md" ? "# AutoOC\n\n"+text:text).write(to:u,atomically:true,encoding:.utf8)}
            result="✓ "+u.path
        } catch {result=error.localizedDescription}
    }
}
private func midProcess(_ executable:String,_ args:[String])throws->(Data,Int32){
    let p=Process(), pipe=Pipe()
    p.executableURL=URL(fileURLWithPath:executable);p.arguments=args;p.standardOutput=pipe;p.standardError=pipe
    try p.run()
    let d=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
    return (d,p.terminationStatus)
}

private struct MidAdvancedView:View {
    let initialEFI:URL?
    var onReport:(String,Bool)->Void
    @State private var document:[String:Any]=[:]
    @State private var source:URL?
    @State private var section="ACPI"
    @State private var xml=""
    @State private var message=""
    @State private var saved:URL?
    @State private var validator:URL?
    @State private var checking=false
    let standard=["ACPI","Booter","DeviceProperties","Kernel","Misc","NVRAM","PlatformInfo","UEFI"]
    var sections:[String]{standard+document.keys.filter{!standard.contains($0)}.sorted()}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Расширенные настройки OpenCore").font(.title)
            Text("XML plist — исходная EFI не изменяется.").foregroundColor(.secondary)
            HStack{
                Button("Открыть config.plist"){openConfig()}
                if source != nil {Text(source!.path).lineLimit(1).truncationMode(.middle)}
            }
            if source != nil {
                HStack(alignment:.top){
                    VStack(alignment:.leading,spacing:6) {
                        ForEach(sections,id:\.self){name in Button(action:{select(name)}){Text((section==name ? "✓ ":"")+name)}}
                    }.frame(width:150,alignment:.leading)
                    MidTextArea(text:$xml,editable:true).frame(minHeight:300)
                }
                HStack{
                    Button("Проверить раздел"){if commit(){message="✓ XML: раздел корректен"}}
                    Button("Сохранить копию config.plist"){saveConfig()}
                }
                HStack{
                    Button("Выбрать ocvalidate"){chooseValidator()}
                    if validator != nil {Text(validator!.lastPathComponent).foregroundColor(.secondary)}
                    Button("Проверить копию ocvalidate"){validate()}.disabled(saved==nil || validator==nil || checking)
                }
                Text("Выбирайте ocvalidate из той же версии OpenCore, что и целевая EFI.").font(.caption).foregroundColor(.secondary)
            }
            if checking {MidSpinner().frame(width:20,height:20)}
            if !message.isEmpty{Text(message).font(.system(.caption,design:.monospaced))}
        }.padding(16).onAppear{
            if self.source==nil,let u=self.initialEFI {
                let candidates=[u.appendingPathComponent("OC/config.plist"),u.appendingPathComponent("EFI/OC/config.plist")]
                if let p=candidates.first(where:{FileManager.default.fileExists(atPath:$0.path)}){self.load(p)}
            }
        }
    }
    func openConfig(){
        let p=NSOpenPanel();p.canChooseDirectories=false;p.canChooseFiles=true;p.allowedFileTypes=["plist"]
        if p.runModal() == .OK,let u=p.url{load(u)}
    }
    func load(_ u:URL){do{
        let d=try PropertyListSerialization.propertyList(from:Data(contentsOf:u),options:[],format:nil)
        guard let dict=d as? [String:Any] else{message="Ожидается словарь config.plist";return}
        document=dict;source=u;saved=nil;section="ACPI";loadSection();message="Загружено: "+u.path
    }catch{message=error.localizedDescription}}
    func loadSection(){do{let d=try PropertyListSerialization.data(fromPropertyList:[section:document[section] ?? [String:Any]()],format:.xml,options:0);xml=String(decoding:d,as:UTF8.self)}catch{message=error.localizedDescription}}
    func commit()->Bool {do{
        guard let d=try PropertyListSerialization.propertyList(from:Data(xml.utf8),options:[],format:nil) as? [String:Any],d.count==1,let v=d[section] else{message="XML должен содержать один раздел: "+section;return false}
        document[section]=v;return true
    }catch{message="XML: "+error.localizedDescription;return false}}
    func select(_ name:String){if commit(){section=name;loadSection()}}
    func saveConfig(){
        guard commit() else{return}
        let p=NSSavePanel();p.nameFieldStringValue="config-autooc.plist";p.allowedFileTypes=["plist"]
        guard p.runModal() == .OK,let u=p.url else{return}
        guard source?.resolvingSymlinksInPath().standardizedFileURL != u.resolvingSymlinksInPath().standardizedFileURL,!FileManager.default.fileExists(atPath:u.path) else{message="Выберите новый файл, существующий файл не изменяется.";return}
        do {let d=try PropertyListSerialization.data(fromPropertyList:document,format:.xml,options:0);try d.write(to:u,options:.withoutOverwriting);saved=u;message="✓ "+u.path}
        catch{message=error.localizedDescription}
    }
    func chooseValidator(){let p=NSOpenPanel();p.canChooseFiles=true;p.canChooseDirectories=false
        if p.runModal() == .OK,let u=p.url,u.lastPathComponent=="ocvalidate",FileManager.default.isExecutableFile(atPath:u.path){validator=u}
        else{message="Выберите исполняемый ocvalidate."}
    }
    func validate(){
        guard let u=saved,let v=validator else{return}
        checking=true
        DispatchQueue.global(qos:.userInitiated).async{
            let result:String;let ok:Bool
            do{let(d,s)=try midProcess(v.path,[u.path]);result="ocvalidate — exit \(s)\n"+String(decoding:d,as:UTF8.self);ok=s==0}
            catch{result=error.localizedDescription;ok=false}
            DispatchQueue.main.async{self.message=result;self.checking=false;self.onReport(result,ok)}
        }
    }
}
private struct MidVolume:Identifiable {var id:String{path};let path:String;let title:String;let format:String;let efi:URL?}
private struct MidDisksView:View {
    var onEFI:(URL)->Void
    @State private var rows:[MidVolume]=[]
    @State private var partitions=""
    @State private var status=""
    @State private var busy=false
    var body:some View{
        VStack(alignment:.leading,spacing:10) {
            Text("Диски и EFI").font(.title)
            Text("Поиск EFI в корне доступных томов. Диски не изменяются.").foregroundColor(.secondary)
            Button("Просканировать диски"){scan()}.disabled(busy)
            if busy{MidSpinner().frame(width:20,height:20)}
            ForEach(rows){r in
                HStack{
                    Text("▣").foregroundColor(.blue)
                    VStack(alignment:.leading){Text(r.title).font(.headline);Text(r.path+" • "+r.format).font(.caption).foregroundColor(.secondary)}
                    Spacer()
                    if r.efi != nil {Button("Выбрать EFI"){self.onEFI(r.efi!)}}
                }.padding(8)
            }
            if !partitions.isEmpty {Text("Все диски и разделы (diskutil)").font(.headline);MidTextArea(text:$partitions).frame(minHeight:200)}
            Text(status).font(.caption).foregroundColor(.secondary)
        }.padding(16)
    }
    func scan(){
        busy=true
        DispatchQueue.global(qos:.userInitiated).async{
            let keys:Set<URLResourceKey>=[.volumeNameKey,.volumeLocalizedFormatDescriptionKey,.volumeIsReadOnlyKey]
            let urls=FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:Array(keys),options:[.skipHiddenVolumes]) ?? []
            let r=urls.map{u->MidVolume in
                let v=try? u.resourceValues(forKeys:keys)
                let candidates=[u,u.appendingPathComponent("EFI",isDirectory:true)]
                let hit=candidates.first{FileManager.default.fileExists(atPath:$0.appendingPathComponent("OC/config.plist").path)}
                return MidVolume(path:u.path,title:v?.volumeName ?? u.lastPathComponent,format:(v?.volumeLocalizedFormatDescription ?? "?")+(v?.volumeIsReadOnly==true ? " • read-only":""),efi:hit)
            }
            let listing=(try? midProcess("/usr/sbin/diskutil",["list"])).map{String(decoding:$0.0,as:UTF8.self)} ?? "diskutil недоступен."
            DispatchQueue.main.async{self.rows=r;self.partitions=listing;self.status="Томов: \(r.count), найдено EFI: \(r.filter{$0.efi != nil}.count). Данные не изменены.";self.busy=false}
        }
    }
}
private struct MidSleepView:View{
    var onReport:(String,Bool)->Void
    @State private var result=""
    @State private var busy=false
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            Text("Диагностика сна").font(.title)
            Text("Только чтение параметров pmset и причин блокировки сна. Не меняет питание и гибернацию.").foregroundColor(.secondary)
            Button("Проверить сон"){scan()}.disabled(busy)
            if busy{MidSpinner().frame(width:20,height:20)}
            if !result.isEmpty{MidTextArea(text:$result).frame(minHeight:300)}
        }.padding(16)
    }
    func scan(){
        busy=true;DispatchQueue.global(qos:.userInitiated).async{
            var output="";var ok=true
            for args in [["-g","custom"],["-g","assertions"],["-g","cap"]]{do{let(d,s)=try midProcess("/usr/bin/pmset",args);output += "pmset "+args.joined(separator:" ")+"\n"+String(decoding:d,as:UTF8.self)+"\n";ok=ok && s==0}catch{output+=error.localizedDescription;ok=false}}
            DispatchQueue.main.async{self.result=output;self.busy=false;self.onReport(output,ok)}
        }
    }
}

private let midTabs:[(String,String,String)]=[
    ("efi","EFI","kext SSDT DeviceProperties config.plist"),
    ("hardware","Устройства","PCI Express ACPI USB GPU Metal Wi-Fi Bluetooth"),
    ("downloads","Загрузки","OpenCore Kexts SHA256 Hackintool"),
    ("advanced","Расширенные","ocvalidate Kernel NVRAM Booter UEFI"),
    ("disks","Диски","EFI APFS NTFS FAT32 exFAT"),
    ("sleep","Сон","pmset sleep hibernate"),
    ("stress","Стресс-тест","CPU RAM GPU stress benchmark"),
    ("about","О программе","AutoOC Universal 2 Intel ARM64")
]
private let midSpotlightNotice=Notification.Name("AutoOCMidSpotlight")
private struct MidSearchView:View {
    @Binding var selected:String
    let lang:String
    @State private var show=false
    @State private var query=""
    var body:some View {
        Button(action:{query="";show=true}) {Text(MidL10n.tr("Поиск",lang))}
            .popover(isPresented:$show){
                VStack(alignment:.leading,spacing:8){
                    TextField(MidL10n.tr("Поиск AutoOC",self.lang),text:self.$query).textFieldStyle(RoundedBorderTextFieldStyle())
                    ForEach(midTabs.filter{self.query.isEmpty || ($0.1+" "+$0.2).localizedCaseInsensitiveContains(self.query)},id:\.0){item in
                        Button(action:{self.selected=item.0;self.show=false}){
                            VStack(alignment:.leading){Text(MidL10n.tr(item.1,self.lang)).font(.headline);Text(item.2).font(.caption).foregroundColor(.secondary)}
                        }.buttonStyle(PlainButtonStyle())
                    }
                }.padding(14).frame(width:320)
            }
    }
}

private struct MidNativeContent:View {
    @Environment(\.colorScheme) var scheme
    @State private var language=UserDefaults.standard.string(forKey:"uiLanguage") ?? "auto"
    @State private var systemLanguages=Locale.preferredLanguages
    @State private var activeTab="efi"
    @State private var swipeMonitor=AutoOCSwipeState()
    @State private var efi:URL?
    @State private var out:URL?
    @State private var kexts:[URL]=[]
    @State private var amls:[URL]=[]
    @State private var dpPath=""
    @State private var dpKey=""
    @State private var dpType="Data"
    @State private var dpValue=""
    @State private var log="Выберите папку EFI. Затем добавьте кексты/SSDT и нажмите «Проверить»."
    @State private var reportOK=true
    @State private var busy=false
    @State private var ready=false
    @State private var confirm=false
    @State private var lastResult:URL?
    @State private var reportWindow:NSWindow?
    @State private var catalog:URL?
    var lang:String{MidL10n.effective(language,systemLanguages)}
    func tr(_ s:String)->String{MidL10n.tr(s,lang)}
    var languageBinding:Binding<String>{Binding(get:{self.language},set:{self.language=$0;UserDefaults.standard.set($0,forKey:"uiLanguage")})}
    func changing(_ binding:Binding<String>)->Binding<String>{Binding(get:{binding.wrappedValue},set:{binding.wrappedValue=$0;self.changed()})}
    var icon:NSImage {let n=scheme == .dark ? "icon-v6-dark":"icon";if let p=Bundle.main.url(forResource:n,withExtension:"png"),let im=NSImage(contentsOf:p){return im};return NSApp.applicationIconImage ?? NSImage(size:NSSize(width:64,height:64))}
    var body:some View {
        VStack(spacing:4){
            HStack{
                Image(nsImage:icon).resizable().aspectRatio(contentMode:.fit).frame(width:54,height:54)
                VStack(alignment:.leading){Text("AutoOC").font(.system(size:25,weight:.bold));Text("1.0 • macOS Catalina – Sonoma").font(.caption).foregroundColor(.secondary)}
                Spacer()
                MidSearchView(selected:$activeTab,lang:lang)
                MidLanguagePicker(selection:languageBinding,code:lang)
            }.padding(14)
            TabView(selection:$activeTab){
                efiPanel.tabItem{Text("EFI")}.tag("efi")
                ScrollView(.vertical){hardwarePanel.padding(14)}.tabItem{Text(tr("Устройства"))}.tag("hardware")
                ScrollView(.vertical){MidDownloadsView().padding(14)}.tabItem{Text(tr("Загрузки"))}.tag("downloads")
                ScrollView(.vertical){MidAdvancedView(initialEFI:efi,onReport:report)}.tabItem{Text(tr("Расширенные"))}.tag("advanced")
                ScrollView(.vertical){MidDisksView(onEFI:{u in self.efi=u;self.changed();self.activeTab="efi"})}.tabItem{Text(tr("Диски"))}.tag("disks")
                ScrollView(.vertical){SleepV1View()}.tabItem{Text(tr("Сон"))}.tag("sleep")
                ScrollView(.vertical){StressV1View()}.tabItem{Text(tr("Стресс-тест"))}.tag("stress")
                aboutPanel.tabItem{Text(tr("О программе"))}.tag("about")
            }
        }.frame(minWidth:640,minHeight:460)
            .environment(\.locale,Locale(identifier:lang))
            .onAppear {self.swipeMonitor.install {direction in
                let tabs=midTabs.map{$0.0};if let i=tabs.firstIndex(of:self.activeTab){self.activeTab=tabs[min(max(0,i+direction),tabs.count-1)]}
            }}
            .onReceive(NotificationCenter.default.publisher(for:NSLocale.currentLocaleDidChangeNotification)){_ in self.systemLanguages=Locale.preferredLanguages}
            .onReceive(NotificationCenter.default.publisher(for:midSpotlightNotice)){note in if let tab=note.object as? String {self.activeTab=tab}}
    }
    var aboutPanel:some View{
        VStack(spacing:12){Image(nsImage:icon).resizable().aspectRatio(contentMode:.fit).frame(width:112,height:112);Text("AutoOC 1.0").font(.largeTitle);Text("Native SwiftUI • macOS Catalina – Sonoma");Text("Intel / Apple Silicon").foregroundColor(.secondary);Text("Автоматический выбор темы macOS").font(.caption)}.padding(30)
    }
    var hardwarePanel:some View{
        VStack(alignment:.leading,spacing:10){
            MidHardwareView(addKext:{u in self.kexts=Array(Set(self.kexts+[u])).sorted{$0.path<$1.path};self.changed()},onReport:report)
            Button(tr("Подобрать из папки кекстов")){chooseDir{self.catalog=$0;self.run("hardware")}}
            Text(tr("Совместимые кандидаты из выбранной папки добавляются в список ниже. Программа не выбирает конфликтующие варианты.")).font(.caption).foregroundColor(.secondary)
            Button(tr("Проверить GPU / Metal / OpenCL / Vulkan / DirectX")){run("graphics")}
        }
    }
    var efiPanel:some View{
        ScrollView(.vertical){
            VStack(alignment:.leading,spacing:12){
                pathPanel
                kextPanel
                acpiPanel
                dpPanel
                HStack{
                    Button(tr("Проверить")){run("preview")}.disabled(efi==nil || busy)
                    Button(tr("Создать копию EFI")){confirm=true}.disabled(efi==nil || out==nil || busy || !ready)
                    if lastResult != nil {Button(tr("Открыть результат")){NSWorkspace.shared.open(self.lastResult!)}}
                    Spacer()
                    if busy {MidSpinner().frame(width:18,height:18);Text(tr("Работаю…")).font(.caption)}
                }
                HStack{Text(tr("Отчёт")).font(.headline);Spacer();Button(tr("Открыть отчёт")){showReport(log,reportOK)}}
                MidTextArea(text:$log).frame(minHeight:180)
                Button(tr("Открыть папку журналов")){NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/AutoOC"))}
            }.padding(18).frame(maxWidth:980)
        }.alert(isPresented:$confirm){Alert(title:Text(self.tr("Создать новую копию EFI?")),message:Text(self.tr("Существующая EFI и внутренние диски не меняются. Перед загрузкой проверьте новую копию подходящим ocvalidate.")),primaryButton:.default(Text(self.tr("Создать"))){self.run("build")},secondaryButton:.cancel(Text(self.tr("Отмена"))))}
    }
    var pathPanel:some View{
        MidPanel(tr("1. Исходная EFI и папка результата")){
            HStack{Button(tr("Выбрать EFI")){chooseDir{self.efi=$0;self.changed()}}.disabled(busy);Text(efi?.path ?? tr("Не выбрана")).lineLimit(1).truncationMode(.middle)}
            HStack{Button(tr("Куда сохранить")){chooseDir{self.out=$0;self.changed()}}.disabled(busy);Text(out?.path ?? tr("Не выбрана")).lineLimit(1).truncationMode(.middle)}
            Text(tr("Оригинальная папка не изменяется. Результат — новая отдельная EFI.")).font(.caption).foregroundColor(.secondary)
        }
    }
    var kextPanel:some View{
        MidPanel("2. Kexts"){
            HStack{
                Button(tr("Добавить кексты")){chooseFiles("kext"){self.kexts=Array(Set(self.kexts+$0)).sorted{$0.path<$1.path};self.changed()}}
                Button(tr("Очистить")){kexts=[];changed()}.disabled(kexts.isEmpty)
            }.disabled(busy)
            Text(kexts.map{$0.lastPathComponent}.joined(separator:", ")).font(.system(.caption,design:.monospaced))
            Text(tr("Автоматически учитываются зависимости и вложенные PlugIns.")).font(.caption).foregroundColor(.secondary)
        }
    }
    var acpiPanel:some View{
        MidPanel("3. ACPI"){
            HStack{Button(tr("Добавить SSDT")){chooseFiles("aml"){self.amls=Array(Set(self.amls+$0)).sorted{$0.path<$1.path};self.changed()}}
                Button(tr("Очистить")){amls=[];changed()}.disabled(amls.isEmpty)
            }.disabled(busy)
            Text(amls.map{$0.lastPathComponent}.joined(separator:", ")).font(.system(.caption,design:.monospaced))
            Text(tr("Проверяется заголовок и контрольная сумма AML.")).font(.caption).foregroundColor(.secondary)
        }
    }
    var dpPanel:some View{
        MidPanel(tr("4. PCI / DeviceProperties (необязательно)")){
            HStack{Button(tr("Устройства")){activeTab="hardware"};Text(tr("Путь устройства введите только если он проверен.")).font(.caption).foregroundColor(.secondary)}
            TextField("PciRoot(0x0)/Pci(0x1,0x0)/Pci(0x0,0x0)",text:changing($dpPath)).disabled(busy)
            HStack{
                TextField(tr("Имя свойства"),text:changing($dpKey))
                Picker(tr("Тип"),selection:changing($dpType)){ForEach(["Data","String","Number","Boolean"],id:\.self){Text($0).tag($0)}}.frame(width:140)
                TextField(tr("Значение"),text:changing($dpValue))
            }.disabled(busy)
        }
    }
    func changed(){ready=false;lastResult=nil}
    func chooseDir(_ handler:(URL)->Void){let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.allowsMultipleSelection=false;if p.runModal() == .OK,let u=p.url{handler(u)}}
    func chooseFiles(_ ext:String,_ handler:([URL])->Void){let p=NSOpenPanel();p.canChooseFiles=true;p.canChooseDirectories=ext=="kext";p.allowsMultipleSelection=true;p.treatsFilePackagesAsDirectories=false;p.allowedFileTypes=[ext];if p.runModal() == .OK{handler(p.urls.filter{$0.pathExtension.lowercased()==ext})}}
    func report(_ s:String,_ ok:Bool){log=s;reportOK=ok;showReport(s,ok)}
    func showReport(_ s:String,_ ok:Bool){
        reportWindow?.close()
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:740,height:580),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        w.title=tr("Результаты AutoOC");w.isReleasedWhenClosed=false
        w.contentViewController=NSHostingController(rootView:MidReportView(text:s,ok:ok,lang:lang))
        reportWindow=w;w.center();w.makeKeyAndOrderFront(nil)
    }
    func run(_ op:String){
        guard !busy else{return}
        #if arch(arm64)
        if op=="hardware"{report("Apple Silicon: подбор Intel-кекстов для текущего Mac не применяется. Используйте редактирование копии EFI для другого компьютера.",false);return}
        #endif
        guard let script=Bundle.main.url(forResource:"autooc_core",withExtension:"py") else {report("Нет движка AutoOC.",false);return}
        let paths=[Bundle.main.url(forResource:"python3",withExtension:nil)?.path ?? "", "/opt/homebrew/bin/python3","/usr/local/bin/python3","/Library/Developer/CommandLineTools/usr/bin/python3","/Applications/Xcode.app/Contents/Developer/usr/bin/python3","/usr/bin/python3"]
        guard let python=paths.first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else{report("Python 3 не найден. Установите Python 3 или Command Line Tools для операций EFI.",false);return}
        var args=[script.path,op]
        if op=="hardware"{if let c=catalog{args += ["--catalog",c.path]}}
        else if op != "graphics"{
            args += ["--efi",efi?.path ?? "","--out",out?.path ?? ""]
            for u in kexts{args += ["--kext",u.path]}
            for u in amls{args += ["--aml",u.path]}
            args += ["--path",dpPath,"--key",dpKey,"--type",dpType,"--value",dpValue]
        }
        let finalArgs=args;let language=lang
        busy=true;log=tr("Проверяю…")
        DispatchQueue.global(qos:.userInitiated).async{
            var msg="";var ok=false;var created:URL?;var selected:[URL]=[]
            do{
                let(d,status)=try midProcess(python,finalArgs)
                msg=String(decoding:d,as:UTF8.self);ok=status==0
                if ok,let json=(try? JSONSerialization.jsonObject(with:d)) as? [String:Any]{
                    var lines:[String]=[]
                    if let p=json["output"] as? String{created=URL(fileURLWithPath:p);lines.append("Готово: "+p)}
                    if let items=json["selected"] as? [String]{selected=items.map{URL(fileURLWithPath:$0)};if !items.isEmpty{lines.append("Подобрано кекстов: \(items.count)")}}
                    let sections=[("actions","ИЗМЕНЕНИЯ"),("order","ПОРЯДОК KEXT"),("warnings","ПРЕДУПРЕЖДЕНИЯ"),("graphics","ГРАФИКА / API"),("recommendations","РЕКОМЕНДАЦИИ ПО КЕКСТАМ"),("pci","PCI УСТРОЙСТВА"),("acpi","ACPI")]
                    for(k,t) in sections{if let vals=json[k] as? [String],!vals.isEmpty{lines.append(MidL10n.tr(t,language));lines += vals.map{"• "+$0}}}
                    if let note=json["note"] as? String{lines.append(note)}
                    if lines.isEmpty {lines.append("Ошибок нет. Изменения не запланированы.")}
                    msg=lines.joined(separator:"\n")
                }
            }catch{msg="Не удалось запустить Python 3: "+error.localizedDescription}
            let logs=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/AutoOC")
            try? FileManager.default.createDirectory(at:logs,withIntermediateDirectories:true)
            try? Data((op+" — "+(ok ? "OK":"FAIL")+"\n"+msg).utf8).write(to:logs.appendingPathComponent("AutoOC-"+UUID().uuidString+".log"),options:.atomic)
            DispatchQueue.main.async{
                if !selected.isEmpty{self.kexts=Array(Set(self.kexts+selected)).sorted{$0.path<$1.path};self.ready=false}
                self.busy=false
                if op=="preview"{self.ready=ok}
                if let c=created{self.lastResult=c}
                self.report(msg,ok)
            }
        }
    }
}
@main final class MidNativeDelegate:NSObject,NSApplicationDelegate{
    private var window:NSWindow?
    static func main(){let app=NSApplication.shared;let delegate=MidNativeDelegate();app.setActivationPolicy(.regular);app.delegate=delegate;withExtendedLifetime(delegate){app.run()}}
    func applicationDidFinishLaunching(_ note:Notification){
        installMenus()
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:1020,height:760),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="AutoOC 1.0";w.contentViewController=NSHostingController(rootView:MidNativeContent());w.contentMinSize=NSSize(width:640,height:460);w.isReleasedWhenClosed=false
        w.setFrameAutosaveName("AutoOCNativeMidWindow");w.center();window=w;w.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        let items=midTabs.map{entry->CSSearchableItem in
            let a=CSSearchableItemAttributeSet(itemContentType:"public.text")
            a.title="AutoOC — "+entry.1;a.contentDescription=entry.2;a.keywords=["AutoOC","OpenCore","Hackintosh","EFI"]
            return CSSearchableItem(uniqueIdentifier:"autooc.mid."+entry.0,domainIdentifier:"com.ilya.autooc.mid",attributeSet:a)
        }
        CSSearchableIndex.default().indexSearchableItems(items){_ in}
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    func application(_ application:NSApplication,continue userActivity:NSUserActivity,restorationHandler:@escaping ([NSUserActivityRestoring])->Void)->Bool{
        if userActivity.activityType==CSSearchableItemActionType,let id=userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,id.hasPrefix("autooc.mid."){
            NotificationCenter.default.post(name:midSpotlightNotice,object:String(id.dropFirst("autooc.mid.".count)));window?.makeKeyAndOrderFront(nil);return true
        }
        return false
    }
    private func installMenus(){
        let root=NSMenu(title:"AutoOC"),appItem=NSMenuItem(),app=NSMenu(title:"AutoOC")
        app.addItem(withTitle:"О программе AutoOC",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator());app.addItem(withTitle:"Скрыть AutoOC",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h");app.addItem(withTitle:"Выйти из AutoOC",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        appItem.submenu=app;root.addItem(appItem)
        let editItem=NSMenuItem();editItem.title="Правка";let edit=NSMenu(title:"Правка")
        edit.addItem(withTitle:"Отменить",action:Selector(("undo:")),keyEquivalent:"z");let redo=edit.addItem(withTitle:"Повторить",action:Selector(("redo:")),keyEquivalent:"z");redo.keyEquivalentModifierMask=[.command,.shift]
        edit.addItem(.separator());edit.addItem(withTitle:"Вырезать",action:#selector(NSText.cut(_:)),keyEquivalent:"x");edit.addItem(withTitle:"Копировать",action:#selector(NSText.copy(_:)),keyEquivalent:"c");edit.addItem(withTitle:"Вставить",action:#selector(NSText.paste(_:)),keyEquivalent:"v");edit.addItem(withTitle:"Выбрать всё",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        editItem.submenu=edit;root.addItem(editItem)
        let windowItem=NSMenuItem();windowItem.title="Окно";let win=NSMenu(title:"Окно")
        win.addItem(withTitle:"Свернуть",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m");win.addItem(withTitle:"Закрыть окно",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        windowItem.submenu=win;root.addItem(windowItem);NSApp.windowsMenu=win;NSApp.mainMenu=root
    }
}
