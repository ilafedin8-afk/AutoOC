import SwiftUI
import AppKit
import UniformTypeIdentifiers

private struct HWV6Property: Decodable, Hashable {
    let name: String
    let value: String
}
private struct HWV6Alternative: Decodable, Hashable {
    let name: String
    let detail: String
    let url: String
}
private struct HWV6Group: Decodable, Hashable {
    let name: String
    let options: [HWV6Alternative]
}
private struct HWV6Device: Decodable, Identifiable {
    let kind: String
    let name: String
    let summary: String
    let properties: [HWV6Property]
    let groups: [HWV6Group]
    var id: String { kind + ":" + name + ":" + summary + ":" + properties.map { $0.value }.joined(separator:"|") }
}
private struct HWV6Result: Decodable {
    let architecture: String
    let devices: [HWV6Device]
    let notes: [String]
    let errors: [String]
}
private struct HWV6Sheet: Identifiable {
    let device: HWV6Device
    let alternatives: Bool
    var id: String { device.id + (alternatives ? "-kext" : "-detail") }
}

struct HardwareV6View: View {
    private let addKext: ((URL)->Void)?
    private let onReport: ((String,Bool)->Void)?
    init(addKext: ((URL)->Void)? = nil, onReport: ((String,Bool)->Void)? = nil) {
        self.addKext=addKext
        self.onReport=onReport
    }
    @State private var result: HWV6Result?
    @State private var busy=false
    @State private var status=""
    @State private var query=""
    @State private var kind="all"
    @State private var page=0
    @State private var sheet: HWV6Sheet?
    private let pageSize=20
    private var filtered: [HWV6Device] {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return (result?.devices ?? []).filter { d in
            (kind=="all" || kind==d.kind) && (q.isEmpty || [d.name,d.summary,d.kind].contains { $0.localizedCaseInsensitiveContains(q) })
        }
    }
    var body: some View {
        GroupBox("Устройства и диагностика") {
            VStack(alignment:.leading, spacing:10) {
                HStack {
                    Button("PCI Express") { scan("pci") }
                    Button("ACPI") { scan("acpi") }
                    Button("USB") { scan("usb") }
                    Button("Полная проверка") { scan("all") }
                    if busy { ProgressView().controlSize(.small) }
                }.disabled(busy)
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                if let result=result {
                    HStack {
                        Text(result.architecture).font(.caption.monospaced())
                        Text("\(result.devices.count) устройств").font(.caption)
                        Spacer()
                        Button("Отчёт") { deliver(result) }
                    }
                    HStack {
                        TextField("Поиск устройства",text:$query).textFieldStyle(.roundedBorder)
                            .onChange(of:query) { page=0 }
                        Picker("Тип",selection:$kind) {
                            Text("Все").tag("all")
                            Text("PCI").tag("PCI")
                            Text("ACPI").tag("ACPI")
                            Text("USB").tag("USB")
                        }.labelsHidden().frame(width:105).onChange(of:kind) { page=0 }
                    }
                    if filtered.isEmpty { Text("Устройства не найдены").foregroundStyle(.secondary) }
                    ForEach(Array(filtered.dropFirst(page*pageSize).prefix(pageSize))) { device in
                        HStack(alignment:.center, spacing:8) {
                            Image(systemName:device.kind=="USB" ? "cable.connector" : (device.kind=="ACPI" ? "list.bullet.indent" : "cpu"))
                                .foregroundStyle(.blue).frame(width:18)
                            VStack(alignment:.leading,spacing:2) {
                                Text(device.name).fontWeight(.medium).lineLimit(1)
                                Text(device.summary).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            if !device.groups.isEmpty { Button(device.kind=="ACPI" ? "SSDT" : "Кексты") { sheet=HWV6Sheet(device:device,alternatives:true) } }
                            Button("Подробнее") { sheet=HWV6Sheet(device:device,alternatives:false) }
                        }.padding(.vertical,4)
                        Divider()
                    }
                    if filtered.count>pageSize {
                        HStack {
                            Button("Назад") { page=max(0,page-1) }.disabled(page==0)
                            Text("\(page+1) / \((filtered.count+pageSize-1)/pageSize)").font(.caption.monospaced())
                            Button("Далее") { page+=1 }.disabled((page+1)*pageSize>=filtered.count)
                        }
                    }
                    ForEach(result.notes,id:\.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                    ForEach(result.errors,id:\.self) { Text($0).font(.caption).foregroundStyle(.red) }
                } else { Text("Выберите отдельное сканирование PCI, ACPI или USB либо проверьте всё оборудование.").font(.caption).foregroundStyle(.secondary) }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
        }.sheet(item:$sheet) { item in
            HWV6Details(item:item,addKext:addKext)
        }
    }
    private func scan(_ mode:String) {
        guard !busy else{return}
        guard let script=Bundle.main.url(forResource:"hardware_v6",withExtension:"py") else {status="Не найден модуль диагностики.";return}
        busy=true;status="Сканирую…"
        DispatchQueue.global(qos:.userInitiated).async {
            let proc=Process(), stdout=Pipe(), stderr=Pipe()
            proc.executableURL=URL(fileURLWithPath:"/usr/bin/python3")
            proc.arguments=[script.path,mode]
            proc.standardOutput=stdout;proc.standardError=stderr
            var data:HWV6Result?, errorText=""
            do {
                try proc.run()
                let bytes=stdout.fileHandleForReading.readDataToEndOfFile()
                let err=stderr.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus==0 else { throw NSError(domain:"AutoOC Hardware",code:Int(proc.terminationStatus),userInfo:[NSLocalizedDescriptionKey:String(decoding:err,as:UTF8.self)]) }
                data=try JSONDecoder().decode(HWV6Result.self,from:bytes)
            } catch {errorText=error.localizedDescription}
            DispatchQueue.main.async {
                busy=false;result=data;page=0;query="";kind="all"
                status=errorText.isEmpty ? "" : "Ошибка диагностики: "+errorText
                if data == nil { onReport?(status,false) }
            }
        }
    }
    private func deliver(_ r:HWV6Result) {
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

private struct HWV6Details:View {
    let item:HWV6Sheet
    let addKext:((URL)->Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var message=""
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(item.device.name).font(.title2.bold())
            Text(item.device.summary).font(.caption.monospaced()).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if !item.alternatives {
                        ForEach(item.device.properties,id:\.self) { p in
                            VStack(alignment:.leading,spacing:3) {
                                Text(p.name).font(.caption).foregroundStyle(.secondary)
                                Text(p.value).font(.system(.body,design:.monospaced)).textSelection(.enabled)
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
                                    if let url=URL(string:option.url),url.scheme=="https" { Link("Официальный источник",destination:url) }
                                    if !option.name.isEmpty,let addKext=addKext {
                                        Button("Выбрать локальный кекст") { choose(option.name,addKext) }
                                    }
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
                                .background(.quaternary,in:RoundedRectangle(cornerRadius:8))
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            if !message.isEmpty { Text(message).font(.caption).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Закрыть") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(18).frame(width:560,height:500)
    }
    private func choose(_ expected:String,_ handler:(URL)->Void) {
        let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=false;panel.allowsMultipleSelection=false
        panel.treatsFilePackagesAsDirectories=false
        if let type=UTType(filenameExtension:"kext"){panel.allowedContentTypes=[type]}
        guard panel.runModal() == .OK,let url=panel.url else{return}
        guard url.lastPathComponent.caseInsensitiveCompare(expected) == .orderedSame else {message="Выбран другой файл: "+url.lastPathComponent;return}
        handler(url)
        message="В список добавлен "+url.lastPathComponent+"; перед записью EFI проверьте совместимость и зависимости."
    }
}
