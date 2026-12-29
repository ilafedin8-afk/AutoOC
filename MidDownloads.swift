import SwiftUI
import Foundation
import AppKit
import CryptoKit

private struct CatalogEntryV6: Identifiable {
    let name: String
    let kind: String
    let source: String
    let instruction: String
    let repository: String?
    var id: String { name }
    var page: URL { URL(string: source)! }
    static func git(_ name: String, _ kind: String, _ repo: String, _ instruction: String) -> Self {
        .init(name:name,kind:kind,source:"https://github.com/"+repo+"/releases",instruction:instruction,repository:repo)
    }
    static func web(_ name: String, _ kind: String, _ url: String, _ instruction: String) -> Self {
        .init(name:name,kind:kind,source:url,instruction:instruction,repository:nil)
    }
    static let entries: [Self] = [
        .git("OpenCore","boot","acidanthera/OpenCorePkg","Загрузчик x86-64. Распакуйте RELEASE и используйте ocvalidate той же версии. Обновляйте EFI только после резервной копии."),
        .git("Lilu","kext","acidanthera/Lilu","Основа для множества патчеров. Добавляйте перед зависимыми кекстами."),
        .git("VirtualSMC","kext","acidanthera/VirtualSMC","Эмуляция SMC для ПК. Не смешивайте с FakeSMC."),
        .git("WhateverGreen","kext","acidanthera/WhateverGreen","Графические патчи. Требует Lilu; проверьте поколение GPU и macOS."),
        .git("AppleALC","kext","acidanthera/AppleALC","Звук HD Audio. Требует Lilu, подходящий layout-id и поддерживаемый кодек."),
        .git("IntelMausi","kext","acidanthera/IntelMausi","Ethernet Intel. Сверьте PCI ID контроллера с документацией."),
        .git("RealtekRTL8111","kext","Mieze/RTL8111_driver_for_OS_X","Ethernet Realtek RTL8111/8168. Сверьте PCI ID."),
        .git("RTL812xLucy","kext","Mieze/RTL812xLucy","Драйвер Realtek 2,5 Гбит/с. Проверьте модель и инструкцию автора."),
        .git("LucyRTL8125Ethernet","kext","Mieze/LucyRTL8125Ethernet","Альтернатива для RTL8125. Не устанавливайте вместе с RTL812xLucy."),
        .git("IntelBluetoothFirmware","kext","OpenIntelWireless/IntelBluetoothFirmware","Прошивка Bluetooth Intel; состав кекстов зависит от версии macOS."),
        .git("itlwm / AirportItlwm","kext","OpenIntelWireless/itlwm","Wi-Fi Intel. Выберите один архив под целевую macOS. itlwm требует HeliPort; варианты не смешивайте."),
        .git("BrcmPatchRAM","kext","acidanthera/BrcmPatchRAM","Bluetooth Broadcom. В архиве несколько компонентов; выбирайте под версию системы."),
        .git("BlueToolFixup","kext","acidanthera/BrcmPatchRAM","Патч Bluetooth для новых версий macOS из набора BrcmPatchRAM. Сверьте совместимость."),
        .git("NVMeFix","kext","acidanthera/NVMeFix","Управление питанием совместимых NVMe. Требует Lilu."),
        .git("RestrictEvents","kext","acidanthera/RestrictEvents","Патчи ограничений и событий для отдельных конфигураций; не обязательный кекст."),
        .git("CPUFriend","kext","acidanthera/CPUFriend","Настройка CPU power management. Профиль должен соответствовать целевому CPU."),
        .git("VoodooPS2","kext","acidanthera/VoodooPS2","PS/2-клавиатура и тачпад. Проверьте протокол ввода устройства."),
        .git("VoodooI2C","kext","VoodooI2C/VoodooI2C","I2C-тачпад или сенсор. Нужен подходящий спутниковый кекст и корректный ACPI."),
        .git("USBToolBox","kext","USBToolBox/kext","USB-контроллеры; создайте карту именно для целевого компьютера."),
        .git("ECEnabler","kext","averycblack/ECEnabler","Чтение полей EC на ноутбуках, если необходимо по документации."),
        .git("BrightnessKeys","kext","acidanthera/BrightnessKeys","Клавиши яркости. Требует Lilu; проверьте ACPI."),
        .git("gfxutil","tool","acidanthera/gfxutil","Утилита PCI-путей. Используйте её для сверки DeviceProperties."),
        .git("MaciASL","tool","acidanthera/MaciASL","Редактор ACPI. Сверяйте таблицы с исходным железом; не добавляйте случайные SSDT."),
        .git("Hackintool","tool","benbaker76/Hackintool","Откройте скачанный архив, затем приложение для диагностики PCI, USB и графики."),
        .git("Macs Fan Control","tool","crystalidea/macs-fan-control","Мониторинг температуры и вентиляторов. Не меняйте режимы охлаждения вслепую."),
        .git("OpenCore Auxiliary Tools (OCAT)","tool","ic005k/OCAuxiliaryTools","Редактор конфигурации EFI. Выберите архив macOS и работайте с копией."),
        .git("OpenCore Legacy Patcher","tool","dortania/OpenCore-Legacy-Patcher","Официальный проект для старых Intel Mac. Не применяйте патчи автоматически."),
        .git("HeliPort","tool","OpenIntelWireless/HeliPort","Графический клиент для itlwm; не нужен при AirportItlwm."),
        .git("USBToolBox mapping","tool","USBToolBox/tool","Утилита для создания карты USB. Выберите архив macOS."),
        .web("ProperTree","tool","https://github.com/corpnewt/ProperTree","Редактор plist. На странице разработчика выберите Code → Download ZIP и запустите ProperTree.command по инструкции."),
        .web("Blackmagic RAW Speed Test","tool","https://www.blackmagicdesign.com/event/blackmagicrawinstaller","Тест декодирования RAW на CPU/GPU. Входит в официальный пакет Blackmagic RAW; загрузка и выбор платформы на сайте производителя."),
        .web("Mac App Store","site","https://apps.apple.com/","Официальный каталог приложений Apple."),
        .web("Dortania OpenCore Install Guide","site","https://dortania.github.io/OpenCore-Install-Guide/","Руководство по созданию EFI, ACPI, кекстам и диагностике."),
        .web("Acidanthera","site","https://github.com/acidanthera","Официальные репозитории OpenCore, Lilu, VirtualSMC и других проектов."),
        .web("OpenIntelWireless","site","https://openintelwireless.github.io/","Документация Intel Wi-Fi и Bluetooth, перечень совместимых устройств."),
        .web("Apple macOS Support","site","https://support.apple.com/macos","Документация Apple по macOS."),
        .web("Macs Fan Control — сайт","site","https://crystalidea.com/macs-fan-control/download","Официальная страница загрузки CrystalIDEA.")
    ]
}

private struct DownloadErrorV6: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
private struct ReleaseV6: Decodable {
    let tag_name: String
    let assets: [AssetV6]
}
private struct AssetV6: Decodable, Identifiable {
    let name: String
    let browser_download_url: String
    let size: Int64
    let digest: String?
    var id: String { browser_download_url }
}

private func assetCandidatesV6(_ assets: [AssetV6], for entry: CatalogEntryV6) -> [AssetV6] {
    var candidates = assets.filter {
        let n = $0.name.lowercased()
        return [".zip",".dmg",".pkg",".tar.gz"].contains(where:{ n.hasSuffix($0) }) &&
            !["debug","symbols","windows","linux",".dsym"].contains(where:{n.contains($0)})
    }
    if entry.name == "Macs Fan Control" {
        candidates = candidates.filter { $0.name.lowercased() == "macsfancontrol.zip" }
    } else if entry.name == "OpenCore Auxiliary Tools (OCAT)" {
        candidates = candidates.filter { $0.name.lowercased().contains("mac") }
    } else if entry.name == "OpenCore Legacy Patcher" {
        candidates = candidates.filter { $0.name == "OpenCore-Patcher.pkg" }
    } else if entry.name == "Hackintool" && candidates.contains(where:{$0.name.lowercased()=="hackintool.zip"}) {
        candidates = candidates.filter{$0.name.lowercased()=="hackintool.zip"}
    } else if entry.name == "USBToolBox mapping" {
        candidates = candidates.filter{$0.name.lowercased().contains("macos")}
    }
    if candidates.count > 1 {
        let preferred = candidates.filter { $0.name.lowercased().contains("release") }
        if preferred.count == 1 { return preferred }
    }
    return candidates.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
}

private final class FileTransferV6: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let asset: AssetV6
    let version: String
    let entry: CatalogEntryV6
    let reportProgress: @Sendable (Double) -> Void
    let completion: @Sendable (Result<(URL,String),Error>) -> Void
    private var finished = false
    init(asset: AssetV6, version: String, entry: CatalogEntryV6, progress: @escaping @Sendable (Double)->Void, completion: @escaping @Sendable (Result<(URL,String),Error>)->Void) {
        self.asset=asset; self.version=version; self.entry=entry; self.reportProgress=progress; self.completion=completion
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let denominator = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : asset.size
        reportProgress(denominator > 0 ? min(1.0,Double(totalBytesWritten)/Double(denominator)) : -1)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard !finished else{return}
        finished=true
        defer { session.finishTasksAndInvalidate() }
        do {
            guard let http=downloadTask.response as? HTTPURLResponse,(200..<300).contains(http.statusCode) else {
                throw DownloadErrorV6(message:"Сервер отклонил загрузку файла.")
            }
            guard asset.name == URL(fileURLWithPath:asset.name).lastPathComponent,
                !asset.name.contains("/"),!asset.name.contains("\\"),!asset.name.hasPrefix(".") else {
                throw DownloadErrorV6(message:"Небезопасное имя архива.")
            }
            let size = (try FileManager.default.attributesOfItem(atPath:location.path)[.size] as? NSNumber)?.int64Value
            guard size == asset.size else { throw DownloadErrorV6(message:"Размер не совпал с данными издателя. Файл отклонён.") }
            let file = try FileHandle(forReadingFrom:location)
            defer { file.closeFile() }
            var hash=SHA256()
            if #available(macOS 10.15.4, *) {
                while let data = try file.read(upToCount:1024*1024),!data.isEmpty { hash.update(data:data) }
            } else {
                while true { let data=file.readData(ofLength:1024*1024);if data.isEmpty{break};hash.update(data:data) }
            }
            let actual=hash.finalize().map{String(format:"%02x",$0)}.joined()
            let evidence: String
            if let expected=asset.digest, !expected.isEmpty {
                guard expected.lowercased() == "sha256:"+actual else {
                    throw DownloadErrorV6(message:"Контрольная сумма SHA-256 не совпала. Файл отклонён.")
                }
                evidence="SHA-256 совпадает с опубликованным GitHub digest."
            } else {
                evidence="Издатель не опубликовал ожидаемый SHA-256 в метаданных GitHub. Хеш вычислен, но не подтверждает подлинность."
            }
            let folder=try FileManager.default.url(for:.downloadsDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            var target=folder.appendingPathComponent(asset.name)
            if FileManager.default.fileExists(atPath:target.path) {
                let base=target.deletingPathExtension().lastPathComponent
                let ext=target.pathExtension
                target=folder.appendingPathComponent(base+"-"+UUID().uuidString.prefix(8)+"."+ext)
            }
            try FileManager.default.moveItem(at:location,to:target)
            let receipt = "AutoOC — "+entry.name+" "+version+"\n"+target.lastPathComponent+"\nИсточник: "+asset.browser_download_url+"\nSHA-256: "+actual+"\n"+evidence+"\n"
            let receiptURL=target.appendingPathExtension("sha256.txt")
            let receiptStatus: String
            do {
                try Data(receipt.utf8).write(to:receiptURL,options:.withoutOverwriting)
                receiptStatus="\nОтчёт SHA-256: "+receiptURL.lastPathComponent
            } catch { receiptStatus="\nНе удалось сохранить отдельный отчёт: "+error.localizedDescription }
            completion(.success((target,"Скачано: "+target.lastPathComponent+"\nSHA-256: "+actual+"\n"+evidence+receiptStatus)))
        } catch { completion(.failure(error)) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !finished else{return}
        finished=true
        completion(.failure(error ?? DownloadErrorV6(message:"Загрузка не завершена.")))
        session.finishTasksAndInvalidate()
    }
}

private final class CatalogDownloaderV6: ObservableObject, @unchecked Sendable {
    static let shared = CatalogDownloaderV6()
    @Published var status=""
    @Published var progress: Double?
    @Published var busy=false
    @Published var candidates:[AssetV6]=[]
    @Published var result:URL?
    @Published var selectedEntry:CatalogEntryV6?
    private var version=""
    private var transfer: URLSession?
    func fetch(_ entry:CatalogEntryV6) {
        guard let repo=entry.repository,!busy else{return}
        busy=true;status="Получаю список официальных файлов…";progress = -1;result=nil;candidates=[];selectedEntry=entry
        var request=URLRequest(url:URL(string:"https://api.github.com/repos/"+repo+"/releases/latest")!)
        request.timeoutInterval=30
        request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        request.setValue("AutoOC/1.0",forHTTPHeaderField:"User-Agent")
        URLSession.shared.dataTask(with:request) { [weak self] data,response,error in
            DispatchQueue.main.async {
                guard let self=self else{return}
                do {
                    if let err=error { throw err }
                    guard let http=response as? HTTPURLResponse, http.statusCode==200,let data=data else {
                        let code=(response as? HTTPURLResponse)?.statusCode ?? 0
                        throw DownloadErrorV6(message:"GitHub API: HTTP \(code). Откройте страницу проекта и выберите файл вручную.")
                    }
                    let release=try JSONDecoder().decode(ReleaseV6.self,from:data)
                    self.version=release.tag_name
                    let list=assetCandidatesV6(release.assets,for:entry)
                    guard !list.isEmpty else {throw DownloadErrorV6(message:"Нет подходящего архива macOS в последнем релизе. Откройте страницу разработчика.")}
                    if list.count == 1 { self.download(list[0]) }
                    else { self.candidates=list;self.status="Выберите архив для целевой версии macOS. Версия релиза: "+self.version;self.progress=nil;self.busy=false }
                } catch { self.finish(.failure(error)) }
            }
        }.resume()
    }
    func download(_ asset:AssetV6) {
        guard let entry=selectedEntry,let repo=entry.repository,
              asset.browser_download_url.lowercased().hasPrefix(("https://github.com/"+repo+"/releases/download/").lowercased()),
              let url=URL(string:asset.browser_download_url),url.scheme=="https",url.host=="github.com" else {
            finish(.failure(DownloadErrorV6(message:"Неожиданный адрес загрузки.")));return
        }
        candidates=[];busy=true;progress=0;status="Скачиваю "+asset.name+"…"
        let delegate=FileTransferV6(asset:asset,version:version,entry:entry,progress:{ [weak self] value in
            DispatchQueue.main.async{ self?.progress=value }
        },completion:{ [weak self] value in
            DispatchQueue.main.async { self?.finish(value) }
        })
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=60;config.timeoutIntervalForResource=1200
        transfer=URLSession(configuration:config,delegate:delegate,delegateQueue:nil)
        var req=URLRequest(url:url);req.setValue("AutoOC/1.0",forHTTPHeaderField:"User-Agent")
        transfer?.downloadTask(with:req).resume()
    }
    func cancel() {
        transfer?.invalidateAndCancel()
    }
    private func finish(_ value:Result<(URL,String),Error>) {
        busy=false;progress=nil;transfer=nil;candidates=[]
        switch value {
        case let .success((url,msg)):result=url;status=msg
        case let .failure(err):result=nil;status="Не удалось скачать: "+err.localizedDescription
        }
    }
}

struct MidDownloadsView: View {
    @ObservedObject private var downloader=CatalogDownloaderV6.shared
    @State private var query=""
    @State private var category="all"
    private let kinds=[("boot","Загрузчик"),("kext","Кексты"),("tool","Утилиты"),("site","Рекомендуемые сайты")]
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                TextField("Поиск по названию или назначению",text:$query).textFieldStyle(.roundedBorder)
                Picker("Каталог",selection:$category) {
                    Text("Все").tag("all")
                    ForEach(kinds,id:\.0) { item in Text(item.1).tag(item.0) }
                }.frame(width:190)
            }
            MidDownloadGroup("Загрузки") {
                VStack(alignment:.leading,spacing:8) {
                    Text("Файлы сохраняются в «Загрузки». AutoOC ничего не устанавливает автоматически.").font(.caption).foregroundColor(.secondary)
                    if let p=downloader.progress {
                        MidDownloadProgress(value:p).frame(height:16)
                        if p>=0 { Text("\(Int(p*100))%").font(.caption) }
                    }
                    if !downloader.status.isEmpty {Text(downloader.status).font(.system(.caption,design:.monospaced)).fixedSize(horizontal:false,vertical:true)}
                    if let result=downloader.result {
                        HStack{
                            Button("Показать в Finder"){NSWorkspace.shared.activateFileViewerSelecting([result])}
                            Button("Копировать отчёт"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(downloader.status,forType:.string)}
                        }
                    }
                    if downloader.busy && (downloader.progress ?? -1) >= 0 {Button("Отменить"){downloader.cancel()}}
                    if !downloader.candidates.isEmpty {
                        ForEach(downloader.candidates) { asset in
                            HStack {
                                Text(asset.name).font(.caption)
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount:asset.size,countStyle:.file)).font(.caption).foregroundColor(.secondary)
                                Button("Скачать"){downloader.download(asset)}
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
            }
            ForEach(kinds.filter{category=="all" || category==$0.0},id:\.0) { kind in
                let entries=CatalogEntryV6.entries.filter {
                    $0.kind==kind.0 && (query.isEmpty || ($0.name+" "+$0.instruction).localizedCaseInsensitiveContains(query))
                }
                if !entries.isEmpty {
                    MidDownloadGroup(kind.1) {
                        VStack(alignment:.leading,spacing:8) {
                            ForEach(entries){ entry in
                                HStack(alignment:.top,spacing:8) {
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(entry.name).font(.headline)
                                        Text(entry.instruction).font(.caption).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true)
                                        Button("Официальный источник"){NSWorkspace.shared.open(entry.page)}.font(.caption)
                                    }.frame(maxWidth:.infinity,alignment:.leading)
                                    if entry.repository != nil {
                                        Button("Скачать"){downloader.fetch(entry)}.disabled(downloader.busy)
                                    } else {
                                        Button(entry.kind=="site" ? "Открыть" : "Скачать на сайте"){NSWorkspace.shared.open(entry.page)}
                                    }
                                }.padding(.vertical,4)
                                if entry.id != entries.last?.id { Divider() }
                            }
                        }.padding(5)
                    }
                }
            }
        }
    }
}

private struct MidDownloadGroup<Content:View>: View {
    let title:String
    let content:Content
    init(_ title:String,@ViewBuilder content:()->Content){self.title=title;self.content=content()}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text(title).font(.headline)
            content
        }.padding(9).frame(maxWidth:.infinity,alignment:.leading)
        .background(RoundedRectangle(cornerRadius:7).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius:7).stroke(Color(NSColor.separatorColor),lineWidth:1))
    }
}
private struct MidDownloadProgress:NSViewRepresentable {
    let value:Double
    func makeNSView(context:Context)->NSProgressIndicator {
        let v=NSProgressIndicator()
        v.style = .bar
        v.minValue=0
        v.maxValue=1
        v.controlSize = .small
        v.isDisplayedWhenStopped=true
        return v
    }
    func updateNSView(_ v:NSProgressIndicator,context:Context) {
        if value<0 {
            v.isIndeterminate=true
            v.startAnimation(nil)
        } else {
            v.stopAnimation(nil)
            v.isIndeterminate=false
            v.doubleValue=min(1,max(0,value))
        }
    }
}
