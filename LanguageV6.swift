import SwiftUI
import Foundation

enum LanguageV6 {
    static let base = "ru"
    static let fullV5: Set<String> = ["ru","en","be","uk","pl","de"]
    static var codes: [String] {
        let directories = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.resourcePath ?? "")) ?? []
        return Set(directories.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.filter { $0 != "Base" }).union(fullV5).sorted()
    }
    static func effective(_ selection: String, preferred: [String]) -> String {
        if selection != "auto" { return match(selection) ?? base }
        for item in preferred { if let code = match(item) { return code } }
        return base
    }
    static func match(_ identifier: String) -> String? {
        let normalized = identifier.replacingOccurrences(of: "_", with: "-")
        let pieces = normalized.split(separator:"-").map(String.init)
        guard let first = pieces.first else { return nil }
        if first.lowercased() == "zh" {
            let wantsTraditional = pieces.contains { ["hant", "tw", "hk", "mo"].contains($0.lowercased()) }
            let candidate = wantsTraditional ? "zh-Hant" : "zh-Hans"
            if codes.contains(candidate) { return candidate }
        }
        let aliases = ["iw":"he", "in":"id", "ji":"yi","no":"nb","tl":"fil","sh":"sr","mo":"ro"]
        let candidate = aliases[first.lowercased()] ?? first.lowercased()
        return codes.first(where: {$0.caseInsensitiveCompare(normalized) == .orderedSame})
            ?? codes.first(where: {$0.caseInsensitiveCompare(candidate) == .orderedSame})
    }
    static func tr(_ value: String, code: String) -> String {
        let sentinel = "__AUTOOC_MISSING_TRANSLATION__"
        if let path=Bundle.main.path(forResource:code,ofType:"lproj"), let bundle=Bundle(path:path) {
            let translated = bundle.localizedString(forKey:value,value:sentinel,table:nil)
            if translated != sentinel { return translated }
        }
        if let path=Bundle.main.path(forResource:base,ofType:"lproj"), let bundle=Bundle(path:path) {
            return bundle.localizedString(forKey:value,value:value,table:nil)
        }
        return value
    }
    static func nativeName(_ code:String) -> String {
        Locale(identifier:code).localizedString(forIdentifier:code) ?? Locale(identifier:code).localizedString(forLanguageCode:code) ?? code
    }
    static func name(_ code:String, in lang:String) -> String {
        let loc = Locale(identifier:lang)
        return loc.localizedString(forIdentifier:code) ?? loc.localizedString(forLanguageCode:code) ?? code
    }
}

struct LanguagePickerV6: View {
    @Binding var selection:String
    var currentSystemLanguage:String
    @State private var show=false
    @State private var query=""
    private var code:String { LanguageV6.effective(selection, preferred: Locale.preferredLanguages) }
    private func tr(_ text:String) -> String { LanguageV6.tr(text,code:code) }
    private var choices:[String] {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        let opts=LanguageV6.codes.sorted { LanguageV6.nativeName($0).localizedCaseInsensitiveCompare(LanguageV6.nativeName($1)) == .orderedAscending }
        guard !q.isEmpty else { return opts }
        return opts.filter { item in
            [item,LanguageV6.nativeName(item),LanguageV6.name(item,in:code),LanguageV6.name(item,in:"en"),LanguageV6.name(item,in:"ru")]
                .contains {$0.range(of:q,options:[.caseInsensitive,.diacriticInsensitive]) != nil}
        }
    }
    var body:some View {
        HStack(spacing:8) {
            Text(tr("Язык"))
            Button {
                query=""
                show.toggle()
            } label: {
                HStack { Image(systemName:"globe"); Text(selection=="auto" ? tr("Автоматически")+" · "+LanguageV6.nativeName(code) : LanguageV6.nativeName(code)); Image(systemName:"chevron.down").font(.caption) }
            }
            .popover(isPresented:$show,arrowEdge:.bottom) {
                VStack(alignment:.leading,spacing:10) {
                    TextField(tr("Поиск"), text:$query).textFieldStyle(.roundedBorder)
                    Button { selection="auto";show=false } label: {
                        HStack { Image(systemName:"gearshape"); Text(tr("Автоматически")); Spacer();if selection=="auto"{Image(systemName:"checkmark")} }
                    }.buttonStyle(.plain)
                    Divider()
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:4) {
                            ForEach(choices,id:\.self) { item in
                                Button { selection=item;show=false } label: {
                                    HStack {
                                        VStack(alignment:.leading,spacing:2) {
                                            Text(LanguageV6.nativeName(item)).fontWeight(.medium)
                                            Text(LanguageV6.name(item,in:code)+" • "+item).font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if !LanguageV6.fullV5.contains(item) { Text("◐").font(.caption).help(tr("Частичный перевод; остальные строки — по-русски.")) }
                                        if selection==item{ Image(systemName:"checkmark").foregroundStyle(.blue) }
                                    }.padding(6).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }.frame(height:350)
                    Text("◐ "+tr("Частичный перевод; остальные строки — по-русски.")).font(.caption2).foregroundStyle(.secondary)
                }.padding(14).frame(width:370)
            }
        }
    }
}
