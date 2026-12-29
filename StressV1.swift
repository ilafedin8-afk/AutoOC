import SwiftUI
import AppKit
struct StressV1View: View {
    var onReport:((String,Bool)->Void)?=nil
    @State private var mode="cpu"
    @State private var seconds=10
    @State private var running=false
    @State private var confirm=false
    @State private var process:Process?
    @State private var report=""
    var body:some View {
      VStack(alignment:.leading,spacing:10) {
        Text("Стресс-тесты • AutoOC").font(.title)
        Text("CPU, память (64 МиБ), Metal. Короткая синтетическая нагрузка, контроль thermal state macOS; результат не заменяет длительный тест стабильности.").font(.caption).foregroundColor(.secondary)
        Picker("Устройство",selection:$mode){Text("CPU").tag("cpu");Text("RAM • 64 MiB").tag("memory");Text("GPU / Metal").tag("gpu")}.disabled(running)
        Picker("Длительность",selection:$seconds){ForEach([5,10,15,20,30],id:\.self){n in Text("\(n) сек").tag(n)}}.disabled(running)
        HStack {
          Button("Запустить тест"){confirm=true}.disabled(running)
          Button("Остановить"){if let p=process,p.isRunning{p.terminate()}}.disabled(!running)
          if running{Text("Тест выполняется…").foregroundColor(.secondary)}
        }
        if !report.isEmpty {ScrollView {Text(report).font(.system(.body,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading).padding(10)}.frame(minHeight:120,maxHeight:300)}
        Text("Температура в °C не измеряется: thermal state — системный индикатор тепловой нагрузки. Сохрани работу перед тестированием.").font(.caption).foregroundColor(.secondary)
      }.padding(16).alert(isPresented:$confirm) {
        Alert(title:Text("Запустить краткий стресс-тест?"),message:Text("Может нагреть компьютер и временно увеличить энергопотребление. При serious/critical thermal state тест остановится. Не выполняй при проблемах охлаждения."),primaryButton:.default(Text("Запустить"),action:start),secondaryButton:.cancel(Text("Отмена")))
      }
    }
    func start(){
      guard !running,let helper=Bundle.main.url(forResource:"StressProbe",withExtension:nil) else{report="Нет StressProbe в приложении.";return}
      let p=Process(),pipe=Pipe()
      p.executableURL=helper;p.arguments=[mode,String(seconds)];p.standardOutput=pipe;p.standardError=pipe
      do {try p.run();process=p;running=true;report=""
        DispatchQueue.global(qos:.utility).async {
          let data=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
          let output=String(decoding:data,as:UTF8.self)
          DispatchQueue.main.async{report=output.isEmpty ? "Тест завершён или остановлен.":output;running=false;process=nil;onReport?(report,p.terminationStatus==0)}
        }
      } catch{report=error.localizedDescription}
    }
}

