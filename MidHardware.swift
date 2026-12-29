import SwiftUI
import AppKit
import OpenCL
import Darwin

private struct MidHWProperty: Decodable, Hashable {
    let name: String
    let value: String
}
private struct MidHWAlternative: Decodable, Hashable {
    let name: String
    let detail: String
    let url: String
}
private struct MidHWGroup: Decodable, Hashable {
    let name: String
    let options: [MidHWAlternative]
}
private struct MidHWDevice: Decodable, Identifiable {
    let kind: String
    let name: String
    let summary: String
    let properties: [MidHWProperty]
    let groups: [MidHWGroup]
    var id: String { kind + ":" + name + ":" + summary + ":" + properties.map { $0.value }.joined(separator:"|") }
}
private struct MidHWResult: Decodable {
    let architecture: String
    let devices: [MidHWDevice]
    let notes: [String]
    let errors: [String]
}
private struct MidHWSheet: Identifiable {
    let device: MidHWDevice
    let alternatives: Bool
    var id: String { device.id + (alternatives ? "-kext" : "-detail") }
}

struct MidHardwareView: View {
    private let addKext: ((URL)->Void)?
    private let onReport: ((String,Bool)->Void)?
    init(addKext: ((URL)->Void)? = nil, onReport: ((String,Bool)->Void)? = nil) {
        self.addKext=addKext
        self.onReport=onReport
    }
    @State private var result: MidHWResult?
    @State private var busy=false
    @State private var status=""
    @State private var query=""
    @State private var kind="all"
    @State private var page=0
    @State private var sheet: MidHWSheet?
    private let pageSize=20
    private var filtered: [MidHWDevice] {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return (result?.devices ?? []).filter { d in
            (kind=="all" || kind==d.kind) && (q.isEmpty || [d.name,d.summary,d.kind].contains { $0.localizedCaseInsensitiveContains(q) })
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Устройства и диагностика").font(.headline)
            VStack(alignment:.leading, spacing:10) {
                HStack {
                    Button("PCI Express") { scan("pci") }
                    Button("ACPI") { scan("acpi") }
                    Button("USB") { scan("usb") }
                    Button("Полная проверка") { scan("all") }
                    Button("Графика / GPU") { graphics() }
                    if busy { MidHWSpinner().frame(width:18,height:18) }
                }.disabled(busy)
                if !status.isEmpty { Text(status).font(.caption).foregroundColor(.secondary) }
                if let result=result {
                    HStack {
                        Text(result.architecture).font(.system(.caption,design:.monospaced))
                        Text("\(result.devices.count) устройств").font(.caption)
                        Spacer()
                        Button("Отчёт") { deliver(result) }
                    }
                    HStack {
                        TextField("Поиск устройства",text:Binding(get:{query},set:{query=$0;page=0})).textFieldStyle(RoundedBorderTextFieldStyle())
                        Picker("Тип",selection:Binding(get:{kind},set:{kind=$0;page=0})) {
                            Text("Все").tag("all")
                            Text("PCI").tag("PCI")
                            Text("ACPI").tag("ACPI")
                            Text("USB").tag("USB")
                        }.labelsHidden().frame(width:105)
                    }
                    if filtered.isEmpty { Text("Устройства не найдены").foregroundColor(.secondary) }
                    ForEach(Array(filtered.dropFirst(page*pageSize).prefix(pageSize))) { device in
                        HStack(alignment:.center, spacing:8) {
                            Text(device.kind=="USB" ? "↔" : (device.kind=="ACPI" ? "≡" : "▣"))
                                .foregroundColor(.blue).frame(width:18)
                            VStack(alignment:.leading,spacing:2) {
                                Text(device.name).fontWeight(.medium).lineLimit(1)
                                Text(device.summary).font(.system(.caption,design:.monospaced)).foregroundColor(.secondary).lineLimit(1)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            if !device.groups.isEmpty { Button(device.kind=="ACPI" ? "SSDT" : "Кексты") { sheet=MidHWSheet(device:device,alternatives:true) } }
                            Button("Подробнее") { sheet=MidHWSheet(device:device,alternatives:false) }
                        }.padding(.vertical,4)
                        Divider()
                    }
                    if filtered.count>pageSize {
                        HStack {
                            Button("Назад") { page=max(0,page-1) }.disabled(page==0)
                            Text("\(page+1) / \((filtered.count+pageSize-1)/pageSize)").font(.system(.caption,design:.monospaced))
                            Button("Далее") { page+=1 }.disabled((page+1)*pageSize>=filtered.count)
                        }
                    }
                    ForEach(result.notes,id:\.self) { Text($0).font(.caption).foregroundColor(.secondary) }
                    ForEach(result.errors,id:\.self) { Text($0).font(.caption).foregroundColor(.red) }
                } else { Text("Выберите отдельное сканирование PCI, ACPI или USB либо проверьте всё оборудование.").font(.caption).foregroundColor(.secondary) }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
        }.padding(8).background(Color(NSColor.controlBackgroundColor)).cornerRadius(8).sheet(item:$sheet) { item in
            MidHWDetails(item:item,addKext:addKext)
        }
    }
    private func scan(_ mode:String) {
        guard !busy else{return}
        guard let script=Bundle.main.url(forResource:"hardware_v6",withExtension:"py") else {status="Не найден модуль диагностики.";return}
        busy=true;status="Сканирую…"
        DispatchQueue.global(qos:.userInitiated).async {
            var data:MidHWResult?, errorText=""
            do {
                guard let python=MidHWPython() else { throw NSError(domain:"AutoOC Hardware",code:1,userInfo:[NSLocalizedDescriptionKey:"Нужен установленный Python 3.9+ (python.org, Homebrew или совместимые Command Line Tools). Автоматическая установка не выполняется."]) }
                let execution=try MidHWRun(python,["-I",script.path,mode],120)
                guard execution.0==0 else { throw NSError(domain:"AutoOC Hardware",code:Int(execution.0),userInfo:[NSLocalizedDescriptionKey:String(decoding:execution.1,as:UTF8.self)]) }
                data=try JSONDecoder().decode(MidHWResult.self,from:execution.1)
            } catch {errorText=error.localizedDescription}
            DispatchQueue.main.async {
                busy=false;result=data;page=0;query="";kind="all"
                status=errorText.isEmpty ? "" : "Ошибка диагностики: "+errorText
                if data == nil { onReport?(status,false) }
            }
        }
    }
    private func graphics() {
        guard !busy else{return}
        busy=true;status="Проверяю графику…"
        DispatchQueue.global(qos:.userInitiated).async {
            var lines=[String](),passed=false
            if let helper=Bundle.main.url(forResource:"GraphicsProbe",withExtension:nil){
                do {
                    let result=try MidHWRun(helper.path,[],30)
                    let devices=try JSONDecoder().decode([String].self,from:result.1)
                    lines.append(contentsOf:devices.map { "Metal: "+$0 })
                    passed=result.0==0 && devices.contains{$0.contains("PASS")} && !devices.contains{$0.contains("FAIL")}
                }catch{lines.append("Metal: "+error.localizedDescription)}
            }else{lines.append("Metal: нет встроенного теста")}
            lines.append(contentsOf:MidHWOpenCL())
            let vkPaths=["/usr/local/lib/libvulkan.1.dylib","/opt/homebrew/lib/libvulkan.1.dylib","/Library/Frameworks/MoltenVK.framework"]
            if let vk=vkPaths.first(where:{FileManager.default.fileExists(atPath:$0)}){lines.append("Vulkan: найден загрузчик "+vk+" (устройство не проверено)")}
            else{lines.append("Vulkan: загрузчик не найден; нативного системного Vulkan у macOS нет")}
            lines.append("DirectX: нативного API в macOS нет")
            let report=lines.joined(separator:"\n")
            DispatchQueue.main.async {
                busy=false;status=passed ? "Тест Metal завершён" : "Metal: проверьте отчёт"
                if let onReport=onReport {onReport(report,passed)}
                else{NSPasteboard.general.clearContents();NSPasteboard.general.setString(report,forType:.string);status+=" — отчёт скопирован"}
            }
        }
    }
    private func deliver(_ r:MidHWResult) {
        var lines = ["AutoOC • Hardware", "Architecture: "+r.architecture, "Devices: \(r.devices.count)"]
        lines.append(contentsOf:r.notes)
        lines.append(contentsOf:r.errors)
        for d in r.devices {
            lines.append("\n"+d.kind+" • "+d.name+" • "+d.summary)
            for p in d.properties { lines.append(p.name+": "+p.value) }
            for g in d.groups {
                lines.append(g.name)
                for o in g.options { lines.append(o.name+" — "+o.detail) }
            }
        }
        let report=lines.joined(separator:"\n")
        if let onReport=onReport {onReport(report,r.errors.isEmpty)}
        else {
            NSPasteboard.general.clearContents();NSPasteboard.general.setString(report,forType:.string)
            status="Отчёт скопирован."
        }
    }
}

private struct MidHWDetails:View {
    let item:MidHWSheet
    let addKext:((URL)->Void)?
    @Environment(\.presentationMode) private var presentationMode
    @State private var message=""
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(item.device.name).font(.system(size:20,weight:.bold))
            Text(item.device.summary).font(.system(.caption,design:.monospaced)).foregroundColor(.secondary)
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if !item.alternatives {
                        ForEach(item.device.properties,id:\.self) { p in
                            VStack(alignment:.leading,spacing:3) {
                                Text(p.name).font(.caption).foregroundColor(.secondary)
                                Text(p.value).font(.system(.body,design:.monospaced))
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            Divider()
                        }
                    }
                    ForEach(item.device.groups,id:\.self) { group in
                        Text(group.name).font(.headline)
                        ForEach(group.options,id:\.self) { option in
                            VStack(alignment:.leading,spacing:4) {
                                if !option.name.isEmpty { Text(option.name).fontWeight(.medium) }
                                Text(option.detail).font(.caption)
                                HStack {
                                    if let url=URL(string:option.url),url.scheme=="https" { Button("Официальный источник") { NSWorkspace.shared.open(url) } }
                                    if !option.name.isEmpty,let addKext=addKext {
                                        Button("Выбрать локальный кекст") { choose(option.name,addKext) }
                                    }
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
                                .background(Color(NSColor.controlBackgroundColor)).cornerRadius(8)
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            if !message.isEmpty { Text(message).font(.caption) }
            HStack {
                Spacer()
                Button("Скопировать свойства") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.device.properties.map { $0.name+": "+$0.value }.joined(separator:"\n"),forType:.string) }
                Button("Закрыть") { presentationMode.wrappedValue.dismiss() }
            }
        }.padding(18).frame(width:560,height:500)
    }
    private func choose(_ expected:String,_ handler:(URL)->Void) {
        let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=false;panel.allowsMultipleSelection=false
        panel.treatsFilePackagesAsDirectories=false
        panel.allowedFileTypes=["kext"]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        guard url.lastPathComponent.caseInsensitiveCompare(expected) == .orderedSame else {message="Выбран другой файл: "+url.lastPathComponent;return}
        handler(url)
        message="В список добавлен "+url.lastPathComponent+"; перед записью EFI проверьте совместимость и зависимости."
    }
}

private struct MidHWSpinner:NSViewRepresentable {
    func makeNSView(context: Context)->NSProgressIndicator {
        let v=NSProgressIndicator();v.style = .spinning;v.controlSize = .small;v.startAnimation(nil);return v
    }
    func updateNSView(_ nsView:NSProgressIndicator, context:Context) {}
}
private func MidHWRun(_ path:String,_ args:[String],_ timeout:TimeInterval)throws->(Int32,Data){
    let task=Process(), pipe=Pipe()
    task.executableURL=URL(fileURLWithPath:path);task.arguments=args
    task.standardOutput=pipe;task.standardError=pipe
    var env=ProcessInfo.processInfo.environment;env.removeValue(forKey:"PYTHONHOME");env.removeValue(forKey:"PYTHONPATH");env["PYTHONNOUSERSITE"]="1";task.environment=env
    try task.run()
    DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+timeout){if task.isRunning{task.terminate()}}
    let data=pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit();return(task.terminationStatus,data)
}
private func MidHWPython()->String?{
    let fm=FileManager.default
    var candidates=["/opt/homebrew/bin/python3","/usr/local/bin/python3","/opt/local/bin/python3"]
    let root="/Library/Frameworks/Python.framework/Versions"
    if let versions=try? fm.contentsOfDirectory(atPath:root){
        for version in versions.sorted(by:{$0.compare($1,options:.numeric) == .orderedDescending}) where version != "Current"{
            candidates.append(root+"/"+version+"/bin/python3")
        }
    }
    if fm.fileExists(atPath:"/Library/Developer/CommandLineTools/usr/bin/python3") || fm.fileExists(atPath:"/Applications/Xcode.app/Contents/Developer/usr/bin/python3"){candidates.append("/usr/bin/python3")}
    for p in candidates where fm.isExecutableFile(atPath:p){
        if let result=try? MidHWRun(p,["-I","-c","import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)"],8),result.0==0{return p}
    }
    return nil
}
private func MidHWOpenCL()->[String] {
    var count:cl_uint=0
    guard clGetPlatformIDs(0,nil,&count)==CL_SUCCESS,count>0,count<256 else{return ["OpenCL: GPU-платформы не найдены"]}
    var platforms=[cl_platform_id?](repeating:nil,count:Int(count))
    guard clGetPlatformIDs(count,&platforms,nil)==CL_SUCCESS else{return ["OpenCL: ошибка перечисления платформ"]}
    var lines=[String]()
    for platform in platforms{
        var gpuCount:cl_uint=0
        guard clGetDeviceIDs(platform,cl_device_type(CL_DEVICE_TYPE_GPU),0,nil,&gpuCount)==CL_SUCCESS,gpuCount>0,gpuCount<256 else{continue}
        var devices=[cl_device_id?](repeating:nil,count:Int(gpuCount))
        guard clGetDeviceIDs(platform,cl_device_type(CL_DEVICE_TYPE_GPU),gpuCount,&devices,nil)==CL_SUCCESS else{continue}
        for device in devices{
            var chars=[CChar](repeating:0,count:1024)
            if clGetDeviceInfo(device,cl_device_info(CL_DEVICE_NAME),chars.count,&chars,nil)==CL_SUCCESS{lines.append("OpenCL GPU: "+String(cString:chars))}
        }
    }
    return lines.isEmpty ? ["OpenCL: GPU не обнаружен"] : lines
}
