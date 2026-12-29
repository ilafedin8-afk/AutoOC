import SwiftUI
import AppKit
struct SleepV1View: View {
    @State private var report=""
    @State private var settings=""
    @State private var busy=false
    @State private var status=""
    @State private var ask=false
    private var intel:Bool {
        #if arch(x86_64)
        true
        #else
        false
        #endif
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            Text("AutoOC Sleep Doctor").font(.title).bold()
            Text("Диагностика сна и пробуждения. Экспериментальный фикс гибернации для Intel Hackintosh; не для Apple Silicon.").foregroundColor(.secondary)
            HStack {
                Button("Проверить сон"){scan()}.disabled(busy)
                Button("Подготовить фикс и откат"){ask=true}.disabled(!intel || settings.isEmpty || busy)
                if busy{Text("Диагностика…").foregroundColor(.secondary)}
            }
            if !status.isEmpty {Text(status).font(.caption).foregroundColor(.secondary)}
            if !report.isEmpty {ScrollView {Text(report).font(.system(.caption,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading).padding(10)}.frame(minHeight:200,maxHeight:320).background(Color.gray.opacity(0.10)).cornerRadius(8)}
        }.padding(12)
        .alert(isPresented:$ask) {
            Alert(title:Text("Подготовить исправление гибернации?"),
                  message:Text("Для Intel Hackintosh с проблемами гибернации. Фикс отключает глубокий сон, standby и autopoweroff там, где они включены; это может увеличить расход батареи и привести к потере данных при разрядке. Будут созданы скрипты применения и отката; ничего не запустится автоматически."),
                  primaryButton:.default(Text("Подготовить"),action:exportScripts),secondaryButton:.cancel(Text("Отмена")))
        }
    }
    func command(_ args:[String])->String {
        let p=Process(),pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/pmset");p.arguments=args;p.standardOutput=pipe;p.standardError=pipe
        do{try p.run();let data=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit();return String(decoding:data,as:UTF8.self)}
        catch{return error.localizedDescription}
    }
    func scan(){
        busy=true
        DispatchQueue.global(qos:.utility).async{
            let custom=command(["-g","custom"])
            let assertions=command(["-g","assertions"])
            let log=command(["-g","log"]).split(separator:"\n").filter {ln in ln.localizedCaseInsensitiveContains("Wake") || ln.localizedCaseInsensitiveContains("Sleep")}.suffix(35).joined(separator:"\n")
            var advice=["Проверить активные блокировки сна в Assertions; не отключать нужные процессы.","Если wake reason содержит XHC/USB — проверить карту USB и внутренний Bluetooth.","Если проблема возникает только при переходе в гибернацию, можно подготовить обратимый фикс."]
            if !intel {advice.append("Apple Silicon: изменение параметров гибернации не предлагается.")}
            let result="PMSET • settings\n"+custom+"\nAssertions\n"+assertions+"\nПоследние события\n"+log+"\n\n"+advice.joined(separator:"\n")
            DispatchQueue.main.async{settings=custom;report=result;busy=false;status="Отчёт собран; настройки не изменены."}
        }
    }
    func exportScripts(){
        guard intel else{return}
        var original:[String:[String:Int]]=[:],source=""
        let keys:Set<String>=["hibernatemode","standby","autopoweroff"]
        for line in settings.split(separator:"\n"){
            let t=line.trimmingCharacters(in:.whitespaces)
            if t=="Battery Power:" {source="-b";continue}
            if t=="AC Power:" {source="-c";continue}
            if t=="UPS Power:" {source="-u";continue}
            let words=t.split(whereSeparator:{$0.isWhitespace})
            if !source.isEmpty,words.count==2,keys.contains(String(words[0])),let value=Int(words[1]),(0...25).contains(value) {
                original[source,default:[:]][String(words[0])]=value
            }
        }
        let changes=original.filter{$0.value.contains{$0.value != 0}}
        if changes.isEmpty{status="Параметры гибернации уже отключены или не поддерживаются.";return}
        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.canCreateDirectories=true;p.prompt="Сохранить комплект"
        guard p.runModal() == .OK,let parent=p.url else{return}
        let folder=parent.appendingPathComponent("AutoOC-Sleep-"+UUID().uuidString.prefix(8),isDirectory:true)
        do{
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            func shell(_ restore:Bool)->String {
                let title=restore ? "Restore saved power settings?" : "Disable hibernation, standby and autopoweroff on Intel Hackintosh?"
                var s="#!/bin/bash\nset -e\nif [[ $(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || echo 0) == 1 ]]; then echo 'Intel only'; exit 1; fi\necho '"+title+"'\necho 'Save your work. Hibernation changes battery use.'\nread -r -p 'Type YES to continue: ' answer\n[[ \"$answer\" == YES ]] || exit 0\n"
                for src in changes.keys.sorted() {
                    let kv=changes[src]!.filter{$0.value != 0}
                    if !kv.isEmpty{s += "/usr/bin/sudo /usr/bin/pmset "+src+" "+kv.keys.sorted().map{key in key+" "+String(restore ? kv[key]!:0)}.joined(separator:" ")+"\n"}
                }
                return s+"/usr/bin/pmset -g custom\necho 'Done. Test sleep and wake on this machine.'\n"
            }
            for (file,restore) in [("Apply-Sleep-Fix.command",false),("Rollback-Sleep-Fix.command",true)] {
                let u=folder.appendingPathComponent(file);try Data(shell(restore).utf8).write(to:u,options:.withoutOverwriting)
                try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:u.path)
            }
            try Data(report.utf8).write(to:folder.appendingPathComponent("Sleep-report.txt"),options:.withoutOverwriting)
            status="Готово: "+folder.path;NSWorkspace.shared.open(folder)
        }catch{status=error.localizedDescription}
    }
}

