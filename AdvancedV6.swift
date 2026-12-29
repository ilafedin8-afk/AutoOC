import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreSpotlight

private func toolOutput(_ path:String,_ args:[String]) throws -> (Data,Int32) {
    let p=Process(), pipe=Pipe()
    p.executableURL=URL(fileURLWithPath:path);p.arguments=args
    p.standardOutput=pipe;p.standardError=pipe
    try p.run()
    let data=pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (data,p.terminationStatus)
}
struct AdvancedV6View: View {
    var initialEFI:URL?
    @State private var document:[String:Any]=[:]
    @State private var source:URL?
    @State private var section="ACPI"
    @State private var xml=""
    @State private var message=""
    @State private var saved:URL?
    @State private var validator:URL?
    @State private var checking=false
    let standard=["ACPI","Booter","DeviceProperties","Kernel","Misc","NVRAM","PlatformInfo","UEFI"]
    var sections:[String] {standard + document.keys.filter{!standard.contains($0)}.sorted()}
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Расширенные настройки OpenCore").font(.title2.bold())
            Text("Редактируйте любое поле в XML plist, включая вложенные массивы и словари. Исходная EFI не изменяется.").foregroundStyle(.secondary)
            HStack {
                Button("Открыть config.plist"){openConfig()}
                if let p=source {Text(p.path).lineLimit(1).truncationMode(.middle)}
            }
            if source != nil {
                HStack(alignment:.top) {
                    VStack(alignment:.leading,spacing:4){
                        ForEach(sections,id:\.self) { name in
                            Button(name){if commitSection(){section=name;loadSection()}}.buttonStyle(.bordered).tint(section==name ? .accentColor : .secondary)
                        }
                    }.frame(width:145,alignment:.leading)
                    TextEditor(text:$xml).font(.system(.body,design:.monospaced)).frame(minHeight:300).border(Color.secondary.opacity(0.35))
                }
                HStack {
                    Button("Проверить раздел"){if commitSection(){message="✓ XML: раздел корректен"}}
                    Button("Сохранить копию config.plist"){saveConfig()}.buttonStyle(.borderedProminent)
                }
                HStack {
                    Button("Выбрать ocvalidate"){chooseValidator()}
                    if let v=validator{Text(v.lastPathComponent).foregroundStyle(.secondary)}
                    Button("Проверить копию ocvalidate"){validate()}.disabled(saved==nil || validator==nil || checking)
                }
                Text("Выбирайте ocvalidate из той же версии OpenCore, что и целевая EFI.").font(.caption).foregroundStyle(.secondary)
            }
            if checking {ProgressView().controlSize(.small)}
            if !message.isEmpty{Text(message).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
        }.padding(16).onAppear {if source==nil,let u=initialEFI {let candidates=[u.appendingPathComponent("OC/config.plist"),u.appendingPathComponent("EFI/OC/config.plist")]; if let p=candidates.first(where:{FileManager.default.fileExists(atPath:$0.path)}){load(p)}}}
    }
    func openConfig(){
        let p=NSOpenPanel();p.canChooseDirectories=false;p.canChooseFiles=true;p.allowedContentTypes=[UTType(filenameExtension:"plist") ?? .data]
        if p.runModal() == .OK,let u=p.url{load(u)}
    }
    func load(_ u:URL){do{
        let d=try PropertyListSerialization.propertyList(from:Data(contentsOf:u),options:[],format:nil)
        guard let dict=d as? [String:Any] else {message="Ожидается словарь config.plist";return}
        document=dict;source=u;saved=nil;section="ACPI";loadSection();message="Загружено: "+u.path
    }catch{message=error.localizedDescription}}
    func loadSection(){
        do {let d=try PropertyListSerialization.data(fromPropertyList:[section:document[section] ?? [String:Any]()],format:.xml,options:0);xml=String(decoding:d,as:UTF8.self)}
        catch{message=error.localizedDescription}
    }
    func commitSection()->Bool {
        do{
            guard let d=try PropertyListSerialization.propertyList(from:Data(xml.utf8),options:[],format:nil) as? [String:Any],d.count==1,let v=d[section] else {message="XML должен содержать один раздел: "+section;return false}
            document[section]=v;return true
        }catch{message="XML: "+error.localizedDescription;return false}
    }
    func saveConfig(){
        guard commitSection() else{return}
        let p=NSSavePanel();p.nameFieldStringValue="config-autooc.plist";p.allowedContentTypes=[UTType(filenameExtension:"plist") ?? .data]
        if p.runModal() == .OK,let u=p.url{
            guard source?.resolvingSymlinksInPath().standardizedFileURL != u.resolvingSymlinksInPath().standardizedFileURL else {message="Нельзя перезаписывать исходный config.plist.";return}
            guard !FileManager.default.fileExists(atPath:u.path) else {message="Выберите новый файл, существующий файл не изменяется.";return}
            do {let d=try PropertyListSerialization.data(fromPropertyList:document,format:.xml,options:0);try d.write(to:u,options:.withoutOverwriting);saved=u;message="✓ "+u.path}
            catch{message=error.localizedDescription}
        }
    }
    func chooseValidator(){let p=NSOpenPanel();p.canChooseFiles=true;p.canChooseDirectories=false;if p.runModal() == .OK,let u=p.url,u.lastPathComponent=="ocvalidate",FileManager.default.isExecutableFile(atPath:u.path){validator=u}else{message="Выберите исполняемый ocvalidate."}}
    func validate(){
        guard let u=saved,let v=validator else{return}
        checking=true
        DispatchQueue.global(qos:.userInitiated).async{
            let result:String
            do{let(d,s)=try toolOutput(v.path,[u.path]);result="ocvalidate — exit \(s)\n"+String(decoding:d,as:UTF8.self)}
            catch{result=error.localizedDescription}
            DispatchQueue.main.async{message=result;checking=false}
        }
    }
}
private struct VolumeRow: Identifiable {
    var id:String {path}
    let path:String
    let title:String
    let format:String
    let efi:URL?
}
struct DisksV6View: View {
    var onEFI:(URL)->Void
    @State private var rows:[VolumeRow]=[]
    @State private var partitions=""
    @State private var status=""
    @State private var busy=false
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            Text("Диски и EFI").font(.title2.bold())
            Text("Поиск EFI в корне доступных томов. NTFS и другие файловые системы читаются через macOS; несмонтированные разделы перечисляются отдельно.").foregroundStyle(.secondary)
            Button("Просканировать диски"){scan()}.buttonStyle(.borderedProminent).disabled(busy)
            if busy{ProgressView().controlSize(.small)}
            ForEach(rows){r in
                HStack {
                    Image(systemName:"externaldrive").foregroundStyle(.blue)
                    VStack(alignment:.leading){Text(r.title).font(.headline);Text(r.path+" • "+r.format).font(.caption).foregroundStyle(.secondary)}
                    Spacer()
                    if let p=r.efi {Button("Выбрать EFI"){onEFI(p)}}
                }.padding(8).background(.quaternary,in:RoundedRectangle(cornerRadius:8))
            }
            if !partitions.isEmpty {
                DisclosureGroup("Все диски и разделы (diskutil)") {Text(partitions).font(.system(.caption,design:.monospaced)).textSelection(.enabled)}
            }
            Text(status).font(.caption).foregroundStyle(.secondary)
        }.padding(16)
    }
    func scan(){
        busy=true
        DispatchQueue.global(qos:.userInitiated).async{
            let keys:Set<URLResourceKey>=[.volumeNameKey,.volumeLocalizedFormatDescriptionKey,.volumeIsReadOnlyKey]
            let urls=FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:Array(keys),options:[.skipHiddenVolumes]) ?? []
            let result=urls.map{u -> VolumeRow in
                let v=try? u.resourceValues(forKeys:keys)
                let candidates=[u,u.appendingPathComponent("EFI",isDirectory:true)]
                let hit=candidates.first{FileManager.default.fileExists(atPath:$0.appendingPathComponent("OC/config.plist").path)}
                return VolumeRow(path:u.path,title:v?.volumeName ?? u.lastPathComponent,format:(v?.volumeLocalizedFormatDescription ?? "?")+(v?.volumeIsReadOnly==true ? " • read-only":""),efi:hit)
            }
            let listing=(try? toolOutput("/usr/sbin/diskutil",["list"])) .map{String(decoding:$0.0,as:UTF8.self)} ?? "diskutil недоступен."
            DispatchQueue.main.async{rows=result;partitions=listing;status="Томов: \(result.count), найдено EFI: \(result.filter{$0.efi != nil}.count). Данные не изменены.";busy=false}
        }
    }
}
enum AutoOCSpotlight {
    static func register() {
        let sections=[("efi","AutoOC — EFI / OpenCore","Kext, SSDT, config.plist"),("hardware","AutoOC — PCI Express и ACPI","Hardware, Wi-Fi, Bluetooth, PCIe"),("downloads","AutoOC — загрузки и утилиты","OpenCore, kext, Hackintool"),("advanced","AutoOC — расширенные настройки","ocvalidate, config.plist"),("disks","AutoOC — диски и EFI","APFS, NTFS, FAT32")]
        let items=sections.map { (id,title,desc) -> CSSearchableItem in
            let attrs=CSSearchableItemAttributeSet(contentType:.text)
            attrs.title=title;attrs.contentDescription=desc;attrs.keywords=["AutoOC","OpenCore","Hackintosh","EFI"]
            return CSSearchableItem(uniqueIdentifier:"autooc."+id,domainIdentifier:"com.ilya.autooc.v1",attributeSet:attrs)
        }
        CSSearchableIndex.default().indexSearchableItems(items){_ in}
    }
}
struct V6Icon:View {
    @Environment(\.colorScheme) var scheme
    var size:CGFloat=64
    var body:some View {
        let name=scheme == .dark ? "icon-v6-dark":"icon"
        if let url=Bundle.main.url(forResource:name,withExtension:"png"),let im=NSImage(contentsOf:url){Image(nsImage:im).resizable().scaledToFit().frame(width:size,height:size)}
        else {Image(systemName:"gearshape.2.fill").font(.system(size:size*0.65)).foregroundStyle(.blue)}
    }
}
struct AboutV6View: View {
    var body:some View {
        VStack(spacing:12){V6Icon(size:112);Text("AutoOC 1.0").font(.largeTitle.bold());Text("Universal 2 • Intel & Apple Silicon").font(.headline);Text("Редактор EFI, диагностика и каталог ресурсов OpenCore").foregroundStyle(.secondary);Text("Автоматический выбор темы macOS").font(.caption)}
            .padding(30)
    }
}

struct SearchV6View:View {
    @Binding var selected:String
    @State private var show=false
    @State private var query=""
    let options:[(String,String,String)]=[
        ("efi","EFI / config.plist","kext SSDT DeviceProperties копировать проверить"),
        ("hardware","Устройства","PCI Express ACPI GPU Metal OpenCL Vulkan DirectX Bluetooth Wi-Fi USB сеть звук"),
        ("downloads","Загрузки","OpenCore кексты драйверы утилиты Hackintool Blackmagic Mac App Store SHA256"),
        ("advanced","Расширенные настройки","ACPI Booter DeviceProperties Kernel Misc NVRAM PlatformInfo UEFI ocvalidate plist"),
        ("disks","Диски","EFI APFS NTFS FAT32 exFAT HFS накопители"),
        ("sleep","Сон","Sleep Doctor fix hibernate pmset гибернация"),
        ("stress","Стресс-тесты","CPU RAM GPU Metal temperature thermal stability"),
        ("about","О программе","версия иконка ARM64 Intel Universal")]
    var body:some View {
        Button {query="";show=true} label:{Image(systemName:"magnifyingglass").help("Поиск AutoOC")}
        .popover(isPresented:$show) {
            VStack(alignment:.leading,spacing:9) {
                TextField("Поиск AutoOC",text:$query).textFieldStyle(.roundedBorder)
                ForEach(options.filter{query.isEmpty || ($0.1+" "+$0.2).localizedCaseInsensitiveContains(query)},id:\.0){item in
                    Button {selected=item.0;show=false} label:{VStack(alignment:.leading){Text(item.1).font(.headline);Text(item.2).lineLimit(1).font(.caption).foregroundStyle(.secondary)}}.buttonStyle(.plain)
                }
            }.padding(14).frame(width:330)
        }
    }
}

