// Generated from the trusted Studio Pro native iOS renderer. Preview uses volatile storage.
import SwiftUI
import Foundation
import Combine

// MARK: - Fixed trusted renderer (spec is data, never executable code)
enum PreviewScreenKind: String, Codable {
    case dashboard,notes,checklist,counter,timer,calculator,links,journal,budget,records,quiz,habits
    var symbol:String {
        switch self {
        case .dashboard:return "square.grid.2x2.fill"
        case .notes:return "note.text"
        case .checklist:return "checklist"
        case .counter:return "plusminus.circle"
        case .timer:return "timer"
        case .calculator:return "plus.slash.minus"
        case .links:return "link"
        case .journal:return "book.closed.fill"
        case .budget:return "list.bullet.rectangle"
        case .records:return "tablecells.fill"
        case .quiz:return "questionmark.bubble.fill"
        case .habits:return "calendar.badge.checkmark"
        }
    }
    var eyebrow:String {
        switch self {
        case .dashboard:return "AT A GLANCE"
        case .notes:return "QUICK CAPTURE"
        case .checklist:return "MAKE PROGRESS"
        case .counter:return "TRACK THE COUNT"
        case .timer:return "FOCUS TIME"
        case .calculator:return "QUICK CALCULATION"
        case .links:return "YOUR REFERENCES"
        case .journal:return "PRIVATE JOURNAL"
        case .budget:return "MANUAL LEDGER"
        case .records:return "YOUR DATABASE"
        case .quiz:return "KNOWLEDGE CHECK"
        case .habits:return "DAILY PROGRESS"
        }
    }
}
enum PreviewStudioTheme: String, Codable {
    case aurora,midnight,emerald,rose,amber
    var base:Color {
        switch self {
        case .aurora:return Color(rgb:0x071a28)
        case .midnight:return Color(rgb:0x0c1025)
        case .emerald:return Color(rgb:0x071d19)
        case .rose:return Color(rgb:0x24111e)
        case .amber:return Color(rgb:0x211708)
        }
    }
    var elevated:Color {
        switch self {
        case .aurora:return Color(rgb:0x183549)
        case .midnight:return Color(rgb:0x222b4f)
        case .emerald:return Color(rgb:0x143f31)
        case .rose:return Color(rgb:0x49243d)
        case .amber:return Color(rgb:0x453417)
        }
    }
    var accent:Color {
        switch self {
        case .aurora:return Color(rgb:0x7ce4f6)
        case .midnight:return Color(rgb:0xb5b5ff)
        case .emerald:return Color(rgb:0x88f2bd)
        case .rose:return Color(rgb:0xffb5d5)
        case .amber:return Color(rgb:0xffd181)
        }
    }
}
private extension Color {
    init(rgb:UInt32) {
        self.init(red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)
    }
}
struct PreviewScreenSpec:Codable {
    let title:String,kind:PreviewScreenKind,description:String,items:[String]
}
struct PreviewAppSpec:Codable {
    let name:String,slug:String,summary:String,theme:PreviewStudioTheme,screens:[PreviewScreenSpec]
    static func load()->PreviewAppSpec? {
        guard let url=Bundle.main.url(forResource:"spec",withExtension:"json"),
              let data=try? Data(contentsOf:url),data.count<=24*1024,
              let value=try? JSONDecoder().decode(PreviewAppSpec.self,from:data),
              value.valid else{return nil}
        return value
    }
    private static func text(_ value:String,_ maxCount:Int,required:Bool=true)->Bool {
        (!required || !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) && value.count<=maxCount &&
        !value.unicodeScalars.contains{ $0.properties.generalCategory == .control || $0.properties.generalCategory == .format }
    }
    var valid:Bool {
        guard Self.text(name,60),Self.text(summary,240,required:false),
              slug.range(of:"^[a-z][a-z0-9]{2,29}$",options:.regularExpression) != nil,
              (1...5).contains(screens.count) else{return false}
        return screens.allSatisfy { screen in
            Self.text(screen.title,50) && Self.text(screen.description,240,required:false) && screen.items.count<=12 &&
            screen.items.allSatisfy{Self.text($0,240,required:true)} &&
            (screen.kind != .links || screen.items.allSatisfy{PreviewPublicLink.checked($0) != nil})
        }
    }
}

/// Conservative syntax-only public web-link allowlist. No fetching, DNS lookup,
/// web view or automatic redirect handling; user taps to open in system browser.
enum PreviewPublicLink {
    static func checked(_ raw:String)->URL? {
        let value=(raw.split(separator:"|",omittingEmptySubsequences:false).last.map(String.init) ?? raw).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty,value.utf8.count<=2048,
              !value.contains("\\"),!value.unicodeScalars.contains(where:{$0.value<=32 || $0.value==127}),
              let components=URLComponents(string:value),components.scheme?.lowercased()=="https",
              components.user==nil,components.password==nil,components.fragment==nil,
              components.port==nil || components.port==443,
              let host=components.host?.lowercased(),host.utf8.count<=253,host.contains("."),
              host.range(of:"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$",options:.regularExpression) != nil,
              let suffix=host.split(separator:".").last,
              suffix.range(of:"^[a-z]{2,63}$",options:.regularExpression) != nil,
              !["local","localhost","internal","home","lan","onion","test","invalid","example","arpa"].contains(String(suffix)),
              !host.hasPrefix("localhost."),!host.hasSuffix(".localhost") else{return nil}
        let forbidden=["password","passwd","token","secret","credential","auth","session","signature","sig","api_key","apikey","email","jwt","refresh","x-amz","x-goog"]
        guard (components.queryItems ?? []).allSatisfy({item in !forbidden.contains(where:{needle in item.name.lowercased().contains(needle)})}) else{return nil}
        return components.url
    }
}
struct PreviewJournalEntry:Codable,Identifiable {
    let id:UUID
    let created:Date
    var text:String
}
struct PreviewBudgetEntry:Codable,Identifiable {
    let id:UUID
    let created:Date
    var label:String
    var cents:Int
}
struct PreviewCustomRecord:Codable,Identifiable { var id=UUID(); var values:[String] }
struct PreviewScreenData:Codable {
    var note=""
    var marked:[Int]=[]
    var count=0
    var step=1
    var timerDuration=300
    var timerRemaining=300
    var timerDeadline:Date?
    var operandA=""
    var operandB=""
    var operation="+"
    var result=""
    var history:[String]=[]
    var urls:[String]=[]
    var journal:[PreviewJournalEntry]=[]
    var ledger:[PreviewBudgetEntry]=[]
    var customRecords:[PreviewCustomRecord]? = nil
    var habitDays:[String:[Int]]? = nil
}

final class PreviewStudioStore:ObservableObject {
    @Published private var records:[String:PreviewScreenData]
    private let storageKey:String
    private let persist:Bool
    init(spec:PreviewAppSpec,persist:Bool=true){
        self.persist=persist
        let key="thompson.studio.data.v1."+spec.slug;storageKey=key
        let stored=persist ? UserDefaults.standard.data(forKey:key) : nil
        if let stored,stored.count<=2_000_000,let decoded=try? JSONDecoder().decode([String:PreviewScreenData].self,from:stored){records=decoded}
        else{records=[:]}
        for index in spec.screens.indices{
            let id=Self.key(index,spec.screens[index].kind)
            if var previous=records[id] {Self.limit(&previous);records[id]=previous}
            else {
                var fresh=PreviewScreenData()
                if spec.screens[index].kind == .notes{fresh.note=String(spec.screens[index].items.joined(separator:"\n").prefix(12000))}
                if spec.screens[index].kind == .links{fresh.urls=spec.screens[index].items}
                records[id]=fresh
            }
        }
    }
    static func key(_ index:Int,_ kind:PreviewScreenKind)->String {"\(index)-"+kind.rawValue}
    func data(_ id:String)->PreviewScreenData {records[id] ?? PreviewScreenData()}
    func change(_ id:String,_ update:(inout PreviewScreenData)->Void){
        var copy=data(id);update(&copy);Self.limit(&copy)
        records[id]=copy
        if persist,let encoded=try? JSONEncoder().encode(records),encoded.count<=2_000_000 {UserDefaults.standard.set(encoded,forKey:storageKey)}
    }
    private static func limit(_ data:inout PreviewScreenData){
        data.customRecords=data.customRecords.map{Array($0.prefix(200)).map{PreviewCustomRecord(id:$0.id,values:Array($0.values.prefix(6)).map{String($0.prefix(160))})}}
        data.habitDays=data.habitDays.map{Dictionary(uniqueKeysWithValues:$0.sorted{$0.key > $1.key}.prefix(366).map{($0.key,Array(Set($0.value.filter{(0..<12).contains($0)})).sorted())})}
        data.note=String(data.note.prefix(12000))
        data.marked=Array(Set(data.marked.filter{(0..<50).contains($0)})).sorted()
        data.count=max(-1_000_000,min(1_000_000,data.count))
        data.step=[1,5,10,100].contains(data.step) ? data.step:1
        data.timerDuration=max(10,min(7200,data.timerDuration));data.timerRemaining=max(0,min(7200,data.timerRemaining))
        if let deadline=data.timerDeadline,deadline.timeIntervalSinceNow>7200{data.timerDeadline=nil}
        data.operandA=String(data.operandA.prefix(32));data.operandB=String(data.operandB.prefix(32));data.result=String(data.result.prefix(120))
        data.history=Array(data.history.prefix(20)).map{String($0.prefix(120))}
        data.urls=Array(data.urls.filter{PreviewPublicLink.checked($0) != nil}.prefix(50))
        data.journal=Array(data.journal.prefix(100)).map{PreviewJournalEntry(id:$0.id,created:$0.created,text:String($0.text.prefix(2000)))}
        data.ledger=Array(data.ledger.filter{(-100_000_000...100_000_000).contains($0.cents)}.prefix(200)).map{PreviewBudgetEntry(id:$0.id,created:$0.created,label:String($0.label.prefix(80)),cents:$0.cents)}
    }
    static func timerLeft(_ data:PreviewScreenData,now:Date)->Int {
        if let deadline=data.timerDeadline{
            let seconds=deadline.timeIntervalSince(now)
            guard seconds.isFinite else{return 0}
            return Int(max(0,min(7200,ceil(seconds))))
        }
        return max(0,min(7200,data.timerRemaining))
    }
}
enum PreviewLocalArithmetic {
    static func value(_ text:String)->Double? {
        let s=text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        guard s.count<=32,let number=Double(s),number.isFinite else{return nil}
        return number
    }
    static func calculate(_ a:String,_ b:String,_ op:String)->String {
        guard let x=value(a),let y=value(b) else{return "Enter two valid numbers."}
        let answer:Double
        switch op {
        case "+":answer=x+y
        case "−":answer=x-y
        case "×":answer=x*y
        case "÷":guard y != 0 else{return "Cannot divide by zero."};answer=x/y
        default:return "Choose an operation."
        }
        guard answer.isFinite else{return "Result is outside the supported range."}
        return String(format:"%.10g",answer)
    }
    static func money(_ cents:Int)->String{
        let formatter=NumberFormatter();formatter.numberStyle = .currency;formatter.currencyCode="GBP"
        return formatter.string(from:NSNumber(value:Double(cents)/100)) ?? "£"+String(format:"%.2f",Double(cents)/100)
    }
    static func positiveCents(_ text:String)->Int?{
        let clean=text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        guard clean.range(of:"^[0-9]{1,7}(?:\\.[0-9]{1,2})?$",options:.regularExpression) != nil else{return nil}
        let parts=clean.split(separator:".",omittingEmptySubsequences:false)
        guard let whole=Int(parts[0]),whole<=1_000_000 else{return nil}
        let pennies=parts.count==2 ? (Int(parts[1]) ?? 0)*(parts[1].count==1 ? 10:1):0
        let total=whole*100+pennies
        return (1...100_000_000).contains(total) ? total:nil
    }
}

// MARK: - Premium visual system
struct PreviewStudioCard<Content:View>:View {
    let theme:PreviewStudioTheme
    @ViewBuilder var content:Content
    var body:some View {
        content.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background{
                RoundedRectangle(cornerRadius:23,style:.continuous)
                    .fill(LinearGradient(colors:[theme.elevated,theme.base.opacity(0.84)],startPoint:.topLeading,endPoint:.bottomTrailing))
            }
            .overlay{
                RoundedRectangle(cornerRadius:23,style:.continuous).strokeBorder(theme.accent.opacity(0.22),lineWidth:1)
            }
    }
}
struct PreviewStudioPill:View {
    let text:String,icon:String,theme:PreviewStudioTheme
    var body:some View {
        Label(text,systemImage:icon).font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
            .padding(.horizontal,10).padding(.vertical,6).background(theme.accent.opacity(0.12),in:Capsule())
    }
}
struct PreviewStudioHero:View {
    let screen:PreviewScreenSpec,theme:PreviewStudioTheme
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                PreviewStudioPill(text:screen.kind.eyebrow,icon:screen.kind.symbol,theme:theme)
                Spacer(minLength:2)
                Image(systemName:screen.kind.symbol).font(.system(size:34,weight:.light))
                    .foregroundStyle(.white,theme.accent)
                    .frame(width:58,height:58).background(theme.accent.opacity(0.14),in:RoundedRectangle(cornerRadius:18))
            }
            Text(screen.title).font(.system(.largeTitle,design:.rounded).weight(.bold)).foregroundStyle(.white)
                .fixedSize(horizontal:false,vertical:true)
            if !screen.description.isEmpty {Text(screen.description).font(.subheadline).foregroundStyle(.white.opacity(0.72))}
        }.padding(.bottom,4)
    }
}
struct PreviewStudioScreen:View {
    let spec:PreviewScreenSpec,theme:PreviewStudioTheme,id:String,appSummary:String
    @ObservedObject var store:PreviewStudioStore
    @Environment(\.openURL) private var openURL
    @State private var newEntry=""
    @State private var amount=""
    @State private var expense=true
    @State private var newURL=""
    @State private var message=""
    @State private var confirmCounter=false
    @State private var values:[String]=Array(repeating:"",count:6)
    @State private var editingRecord:UUID?
    @State private var searchText=""
    @State private var quizIndex=0
    @State private var quizCorrect=0
    @State private var selectedAnswer:String?
    @State private var quizFinished=false
    @State private var pendingDelete:UUID?
    @State private var confirmDelete=false
    private var state:PreviewScreenData{store.data(id)}
    private func binding<T>(_ keyPath:WritableKeyPath<PreviewScreenData,T>)->Binding<T> {
        Binding(get:{store.data(id)[keyPath:keyPath]},set:{value in store.change(id){$0[keyPath:keyPath]=value}})
    }
    private func change(_ mutation:(inout PreviewScreenData)->Void){store.change(id,mutation)}
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:17){
                PreviewStudioHero(screen:spec,theme:theme)
                if !appSummary.isEmpty{Text(appSummary).font(.footnote).foregroundStyle(.secondary).padding(.bottom,2)}
                renderer
                if [.counter,.timer,.calculator,.journal,.budget].contains(spec.kind) && !spec.items.isEmpty {referenceItems}
                if !message.isEmpty{Text(message).font(.footnote).foregroundStyle(theme.accent)}
                Label("Local data · no online account",systemImage:"lock.shield").font(.caption2).foregroundStyle(.secondary).padding(.top,3)
            }.padding(.horizontal,18).padding(.top,14).padding(.bottom,28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background{
            ZStack{
                theme.base.ignoresSafeArea()
                RadialGradient(colors:[theme.accent.opacity(0.15),.clear],center:.topTrailing,startRadius:0,endRadius:300).ignoresSafeArea()
            }
        }
        .confirmationDialog("Remove this record?",isPresented:$confirmDelete,titleVisibility:.visible){
            Button("Remove",role:.destructive){ if let id=pendingDelete{change{$0.customRecords?.removeAll{$0.id==id}}};pendingDelete=nil }
        }
        .alert("Reset the counter?",isPresented:$confirmCounter){
            Button("Reset",role:.destructive){change{$0.count=0}}
            Button("Cancel",role:.cancel){}
        }
    }
    @ViewBuilder private var renderer:some View {
        switch spec.kind{
        case .dashboard:dashboard
        case .notes:notes
        case .checklist:checklist
        case .counter:counter
        case .timer:timer
        case .calculator:calculator
        case .links:links
        case .journal:journal
        case .budget:budget
        case .records:customRecords
        case .quiz:quiz
        case .habits:habits
        }
    }
    private var referenceItems:some View{
        PreviewStudioCard(theme:theme){
            VStack(alignment:.leading,spacing:10){
                Text("QUICK REFERENCE").font(.caption.bold()).foregroundStyle(theme.accent)
                ForEach(Array(spec.items.enumerated()),id:\.offset){ _,item in
                    Label(item,systemImage:"sparkle").font(.footnote).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
    private var dashboard:some View {
        VStack(spacing:13){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:12){
                    Text("TODAY'S OVERVIEW").font(.caption.bold()).foregroundStyle(theme.accent)
                    Text(Date(),style:.date).font(.title3.bold())
                    Text("Your space, at your pace. Mark the highlights that matter.").font(.subheadline).foregroundStyle(.secondary)
                    HStack{
                        Text("\(state.marked.count)").font(.system(size:44,weight:.bold,design:.rounded)).foregroundStyle(theme.accent)
                        VStack(alignment:.leading){Text("Highlights").font(.headline);Text("Saved on this device").font(.caption).foregroundStyle(.secondary)}
                        Spacer()
                    }
                }
            }
            if spec.items.isEmpty{emptyCard("Nothing listed yet",icon:"sparkles")}
            ForEach(Array(spec.items.enumerated()),id:\.offset){index,item in
                PreviewStudioCard(theme:theme){
                    Button{
                        toggle(index)
                    }label:{
                        HStack(alignment:.top,spacing:12){
                            Image(systemName:state.marked.contains(index) ? "bookmark.fill":"bookmark").font(.title3).foregroundStyle(theme.accent)
                            Text(item).font(.body).multilineTextAlignment(.leading).foregroundStyle(.white)
                            Spacer(minLength:2)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.buttonStyle(.plain).accessibilityLabel(state.marked.contains(index) ? "Remove highlight: "+item:"Save highlight: "+item)
                }
            }
        }
    }
    private var notes:some View{
        PreviewStudioCard(theme:theme){
            VStack(alignment:.leading,spacing:10){
                HStack{
                    Label("Private note",systemImage:"pencil.line").font(.headline)
                    Spacer();Text("\(state.note.count) chars").font(.caption).foregroundStyle(.secondary)
                }
                TextEditor(text:binding(\.note)).font(.body).scrollContentBackground(.hidden).frame(minHeight:260)
                    .padding(5).background(.black.opacity(0.22),in:RoundedRectangle(cornerRadius:12))
                    .accessibilityLabel("Write your note")
                Label("Saved automatically on this device",systemImage:"checkmark.seal").font(.caption).foregroundStyle(theme.accent)
            }
        }
    }
    private func toggle(_ index:Int){change{record in if record.marked.contains(index){record.marked.removeAll{$0==index}}else{record.marked.append(index)}}}
    private var checklist:some View{
        VStack(spacing:13){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:10){
                    let completed=spec.items.indices.filter{state.marked.contains($0)}.count
                    HStack{Text("\(completed) / \(spec.items.count)").font(.system(.title,design:.rounded).weight(.bold));Spacer();PreviewStudioPill(text:"COMPLETE",icon:"checkmark.circle",theme:theme)}
                    ProgressView(value:Double(completed),total:Double(max(1,spec.items.count))).tint(theme.accent)
                }
            }
            if spec.items.isEmpty{emptyCard("No checklist items supplied",icon:"checklist")}
            ForEach(Array(spec.items.enumerated()),id:\.offset){index,item in
                PreviewStudioCard(theme:theme){
                    Button{toggle(index)}label:{
                        HStack(alignment:.top,spacing:12){
                            Image(systemName:state.marked.contains(index) ? "checkmark.circle.fill":"circle")
                                .font(.title2).foregroundStyle(theme.accent)
                            Text(item).strikethrough(state.marked.contains(index)).foregroundStyle(state.marked.contains(index) ? Color.secondary:Color.white).multilineTextAlignment(.leading)
                            Spacer(minLength:2)
                        }
                    }.buttonStyle(.plain).accessibilityLabel((state.marked.contains(index) ? "Completed: ":"Incomplete: ")+item)
                }
            }
        }
    }
    private var counter:some View{
        PreviewStudioCard(theme:theme){
            VStack(spacing:18){
                Text("CURRENT TOTAL").font(.caption.bold()).tracking(2).foregroundStyle(theme.accent)
                Text(state.count.formatted()).font(.system(size:56,weight:.bold,design:.rounded)).monospacedDigit().minimumScaleFactor(0.4).lineLimit(1)
                HStack(spacing:13){
                    Button{change{$0.count-=$0.step}}label:{Label("Subtract",systemImage:"minus.circle.fill").frame(maxWidth:.infinity)}
                    Button{change{$0.count+=$0.step}}label:{Label("Add",systemImage:"plus.circle.fill").frame(maxWidth:.infinity)}
                }.buttonStyle(.borderedProminent).tint(theme.accent)
                Picker("Step",selection:binding(\.step)){ForEach([1,5,10,100],id:\.self){Text("\($0)").tag($0)}}.pickerStyle(.segmented)
                Button("Reset counter",role:.destructive){confirmCounter=true}.buttonStyle(.bordered)
            }.frame(maxWidth:.infinity)
        }
    }
    private var timer:some View{
        PreviewStudioCard(theme:theme){
            TimelineView(.periodic(from:.now,by:1)){ context in
                let left=PreviewStudioStore.timerLeft(state,now:context.date)
                let active=state.timerDeadline != nil && left>0
                VStack(spacing:16){
                    ZStack{
                        Circle().stroke(theme.accent.opacity(0.12),lineWidth:10)
                        Circle().trim(from:0,to:min(1,CGFloat(left)/CGFloat(max(1,state.timerDuration))))
                            .stroke(theme.accent,style:StrokeStyle(lineWidth:10,lineCap:.round)).rotationEffect(.degrees(-90))
                        VStack(spacing:6){
                            Text(String(format:"%02d:%02d",left/60,left%60)).font(.system(size:40,weight:.bold,design:.rounded)).monospacedDigit()
                            Text(left==0 ? "FINISHED":active ? "RUNNING":"READY").font(.caption.bold()).foregroundStyle(theme.accent)
                        }
                    }.frame(width:184,height:184).padding(.top,12)
                    HStack{
                        Button(active ? "Pause":"Start"){
                            change{ record in
                                if active{record.timerRemaining=left;record.timerDeadline=nil}
                                else{let start=left>0 ? left:record.timerDuration;record.timerRemaining=start;record.timerDeadline=Date().addingTimeInterval(Double(start))}
                            }
                        }.buttonStyle(.borderedProminent).tint(theme.accent)
                        Button("Reset"){change{$0.timerDeadline=nil;$0.timerRemaining=$0.timerDuration}}.buttonStyle(.bordered)
                    }
                    Stepper("Duration: \(state.timerDuration/60)m \(state.timerDuration%60)s",value:Binding(get:{state.timerDuration},set:{seconds in change{$0.timerDuration=seconds;$0.timerRemaining=seconds;$0.timerDeadline=nil}}),in:10...7200,step:10)
                        .disabled(active)
                    Text("Continues by timestamp when the app closes. No notifications or background service.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth:.infinity)
            }
        }
    }
    private var calculator:some View{
        VStack(spacing:13){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:13){
                    TextField("First number",text:binding(\.operandA)).keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder).accessibilityLabel("First number")
                    Picker("Operation",selection:binding(\.operation)){ForEach(["+","−","×","÷"],id:\.self){Text($0).tag($0)}}.pickerStyle(.segmented)
                    TextField("Second number",text:binding(\.operandB)).keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder).accessibilityLabel("Second number")
                    Button{
                        let answer=PreviewLocalArithmetic.calculate(state.operandA,state.operandB,state.operation)
                        change{$0.result=answer;if Double(answer) != nil{$0.history.insert($0.operandA+" "+$0.operation+" "+$0.operandB+" = "+answer,at:0)}}
                    }label:{Label("Calculate",systemImage:"equal.circle.fill").frame(maxWidth:.infinity)}
                        .buttonStyle(.borderedProminent).tint(theme.accent)
                    Text(state.result.isEmpty ? "—":state.result).font(.system(.title2,design:.rounded).weight(.bold)).foregroundStyle(theme.accent).textSelection(.enabled)
                }
            }
            if !state.history.isEmpty{
                PreviewStudioCard(theme:theme){
                    VStack(alignment:.leading,spacing:10){
                        HStack{Text("LOCAL HISTORY").font(.caption.bold()).foregroundStyle(theme.accent);Spacer();Button("Clear"){change{$0.history=[]}}.font(.caption)}
                        ForEach(Array(state.history.enumerated()),id:\.offset){_,entry in Text(entry).font(.footnote).textSelection(.enabled)}
                    }
                }
            }
        }
    }
    private var links:some View{
        VStack(spacing:12){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:12){
                    Text("ADD PUBLIC HTTPS LINK").font(.caption.bold()).foregroundStyle(theme.accent)
                    TextField("https://example.com",text:$newURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                    Button("Save link"){
                        let link=newURL.trimmingCharacters(in:.whitespacesAndNewlines)
                        guard PreviewPublicLink.checked(link) != nil,!state.urls.contains(link),state.urls.count<50 else{message="Use a unique public HTTPS address without credentials.";return}
                        change{$0.urls.append(link)};newURL="";message="Link saved locally."
                    }.buttonStyle(.borderedProminent).tint(theme.accent)
                    Text("Links open only on your tap in your browser. No automatic network access.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if state.urls.isEmpty{emptyCard("No links saved",icon:"link")}
            ForEach(Array(state.urls.enumerated()),id:\.offset){index,raw in
                if let url=PreviewPublicLink.checked(raw){
                    PreviewStudioCard(theme:theme){
                        HStack(spacing:12){
                            Button{openURL(url)}label:{
                                HStack(alignment:.top,spacing:8){
                                    Image(systemName:"arrow.up.right.square").foregroundStyle(theme.accent)
                                    VStack(alignment:.leading,spacing:3){Text(raw.contains("|") ? String(raw.split(separator:"|",maxSplits:1,omittingEmptySubsequences:false)[0]).trimmingCharacters(in:.whitespacesAndNewlines) : (url.host ?? "Public website")).font(.headline);Text(raw).font(.caption).foregroundStyle(.secondary).lineLimit(2)}
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.buttonStyle(.plain)
                            Button(role:.destructive){change{if $0.urls.indices.contains(index){$0.urls.remove(at:index)}}}label:{Image(systemName:"trash")}.buttonStyle(.borderless).accessibilityLabel("Remove link")
                        }
                    }
                }
            }
        }
    }
    private var journal:some View{
        VStack(spacing:12){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:12){
                    Text("NEW ENTRY").font(.caption.bold()).foregroundStyle(theme.accent)
                    TextEditor(text:$newEntry).scrollContentBackground(.hidden).frame(minHeight:125).padding(4)
                        .background(.black.opacity(0.2),in:RoundedRectangle(cornerRadius:12))
                        .accessibilityLabel("Journal entry").onChange(of:newEntry){v in if v.count>2000{newEntry=String(v.prefix(2000))}}
                    Button("Save entry"){
                        let text=newEntry.trimmingCharacters(in:.whitespacesAndNewlines)
                        guard !text.isEmpty,state.journal.count<100 else{message="Write something first; the local journal keeps up to 100 entries.";return}
                        change{$0.journal.insert(PreviewJournalEntry(id:UUID(),created:Date(),text:text),at:0)}
                        newEntry="";message="Private entry saved."
                    }.buttonStyle(.borderedProminent).tint(theme.accent)
                }
            }
            if state.journal.isEmpty{emptyCard("Your journal starts here",icon:"book")}
            ForEach(state.journal){entry in
                PreviewStudioCard(theme:theme){
                    VStack(alignment:.leading,spacing:8){
                        HStack{Text(entry.created,style:.date).font(.caption.bold()).foregroundStyle(theme.accent);Spacer();Button(role:.destructive){change{$0.journal.removeAll{$0.id==entry.id}}}label:{Image(systemName:"trash")}.accessibilityLabel("Delete entry")}
                        Text(entry.text).textSelection(.enabled)
                    }
                }
            }
        }
    }
    private var budget:some View{
        let income=state.ledger.filter{$0.cents>0}.reduce(0){$0+$1.cents}
        let outgo=state.ledger.filter{$0.cents<0}.reduce(0){$0-$1.cents}
        return VStack(spacing:13){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:12){
                    Text("MANUAL BALANCE · GBP").font(.caption.bold()).foregroundStyle(theme.accent)
                    Text(PreviewLocalArithmetic.money(income-outgo)).font(.system(.largeTitle,design:.rounded).weight(.bold)).minimumScaleFactor(0.5).lineLimit(1)
                    HStack(alignment:.top){VStack(alignment:.leading){Text("In").font(.caption);Text(PreviewLocalArithmetic.money(income)).foregroundStyle(theme.accent)};Spacer();VStack(alignment:.leading){Text("Out").font(.caption);Text(PreviewLocalArithmetic.money(outgo)).foregroundStyle(.orange)}}
                }
            }
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:12){
                    Text("ADD MANUAL ENTRY").font(.caption.bold()).foregroundStyle(theme.accent)
                    Picker("Entry type",selection:$expense){Text("Expense").tag(true);Text("Income").tag(false)}.pickerStyle(.segmented)
                    TextField("Description",text:$newEntry).textFieldStyle(.roundedBorder).onChange(of:newEntry){v in if v.count>80{newEntry=String(v.prefix(80))}}
                    TextField("Amount in pounds",text:$amount).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                    Button("Record locally"){
                        let label=newEntry.trimmingCharacters(in:.whitespacesAndNewlines)
                        guard !label.isEmpty,let cents=PreviewLocalArithmetic.positiveCents(amount),state.ledger.count<200 else{message="Enter a description and a positive GBP amount (up to two decimals).";return}
                        let signed=expense ? -cents:cents
                        change{$0.ledger.insert(PreviewBudgetEntry(id:UUID(),created:Date(),label:label,cents:signed),at:0)}
                        newEntry="";amount="";message="Manual entry recorded."
                    }.buttonStyle(.borderedProminent).tint(theme.accent)
                    Text("A simple record of amounts you enter. No bank connection, payment or investment advice.").font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(state.ledger){entry in
                PreviewStudioCard(theme:theme){
                    HStack{
                        VStack(alignment:.leading,spacing:4){Text(entry.label).font(.headline);Text(entry.created,style:.date).font(.caption).foregroundStyle(.secondary)}
                        Spacer();Text(PreviewLocalArithmetic.money(entry.cents)).font(.subheadline.bold()).foregroundStyle(entry.cents>=0 ? theme.accent:.orange)
                        Button(role:.destructive){change{$0.ledger.removeAll{$0.id==entry.id}}}label:{Image(systemName:"trash")}.buttonStyle(.borderless).accessibilityLabel("Remove ledger entry")
                    }
                }
            }
        }
    }
    private var fields:[[String]]{spec.items.prefix(6).map{$0.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}}.filter{$0.count==2}}
    private var records:[PreviewCustomRecord]{state.customRecords ?? []}
    private func value(_ index:Int)->Binding<String>{Binding(get:{values[index]},set:{values[index]=String($0.prefix(160))})}
    private func resetForm(){values=Array(repeating:"",count:6);editingRecord=nil}
    private func saveRecord(){
        guard fields.count>0,fields.indices.allSatisfy({ i in
            let v=values[i].trimmingCharacters(in:.whitespacesAndNewlines)
            if v.isEmpty{return false}
            if fields[i][1]=="number"{return Double(v).map{$0.isFinite && abs($0)<=1e9} ?? false}
            if fields[i][1]=="date"{return v.range(of:"^[0-9]{4}-[0-9]{2}-[0-9]{2}$",options:.regularExpression) != nil && ISO8601DateFormatter().date(from:v+"T00:00:00Z") != nil}
            if fields[i][1]=="status"{return ["To do","In progress","Done"].contains(v)}
            return true
        }) else{message="Complete all fields with valid values.";return}
        let clean=fields.indices.map{values[$0].trimmingCharacters(in:.whitespacesAndNewlines)}
        if let id=editingRecord{change{ data in if let index=data.customRecords?.firstIndex(where:{$0.id==id}){data.customRecords?[index].values=clean}}}
        else {guard records.count<200 else{message="Maximum 200 records.";return};change{data in var list=data.customRecords ?? [];list.append(PreviewCustomRecord(values:clean));data.customRecords=list}}
        resetForm();message="Saved locally."
    }
    private var customRecords:some View{
        VStack(spacing:13){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:10){
                    Text("COLLECTION").font(.caption.bold()).foregroundStyle(theme.accent)
                    Text("\(records.count) records").font(.system(.largeTitle,design:.rounded).bold())
                    ForEach(fields.indices.filter{fields[$0][1]=="number"},id:\.self){i in
                        let total=records.compactMap{r in r.values.indices.contains(i) ? Double(r.values[i]):nil}.reduce(0,+)
                        HStack{Text("Total "+fields[i][0]).foregroundStyle(.secondary);Spacer();Text(String(format:"%.6g",total)).bold().foregroundStyle(theme.accent)}
                    }
                }
            }
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:12){
                    Text(editingRecord == nil ? "Add record":"Edit record").font(.title3.bold())
                    ForEach(fields.indices,id:\.self){i in
                        VStack(alignment:.leading,spacing:5){
                            Text(fields[i][0]).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            if fields[i][1]=="status" {
                                Picker(fields[i][0],selection:value(i)){Text("Select").tag("");ForEach(["To do","In progress","Done"],id:\.self){Text($0).tag($0)}}.pickerStyle(.menu)
                            }else{
                                TextField(fields[i][1]=="date" ? "YYYY-MM-DD":fields[i][0],text:value(i)).textFieldStyle(.roundedBorder).keyboardType(fields[i][1]=="number" ? .numbersAndPunctuation:.default)
                            }
                        }
                    }
                    Button(editingRecord == nil ? "Add to collection":"Save changes"){saveRecord()}.buttonStyle(.borderedProminent).frame(maxWidth:.infinity)
                    if editingRecord != nil{Button("Cancel edit"){resetForm()}.buttonStyle(.bordered)}
                }
            }
            TextField("Search records",text:$searchText).textFieldStyle(.roundedBorder)
            ForEach(records.reversed().filter{ record in searchText.isEmpty || record.values.joined(separator:" ").localizedCaseInsensitiveContains(searchText) }){record in
                PreviewStudioCard(theme:theme){
                    VStack(alignment:.leading,spacing:9){
                        Text(record.values.first ?? "Record").font(.headline)
                        ForEach(fields.indices,id:\.self){i in
                            if record.values.indices.contains(i){HStack(alignment:.top){Text(fields[i][0]).foregroundStyle(.secondary);Spacer();Text(record.values[i]).multilineTextAlignment(.trailing)}.font(.subheadline)}
                        }
                        HStack{
                            Button("Edit"){resetForm();editingRecord=record.id;for i in record.values.indices where i<6{values[i]=record.values[i]}}.buttonStyle(.bordered)
                            Spacer();Button("Delete",role:.destructive){pendingDelete=record.id;confirmDelete=true}.buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }
    private var questions:[[String]]{spec.items.map{$0.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}}.filter{$0.count==4}}
    private var quiz:some View{
        PreviewStudioCard(theme:theme){
            VStack(alignment:.leading,spacing:14){
                if questions.isEmpty{Text("No quiz questions configured.")}
                else if quizFinished {
                    Text("Session complete").font(.title.bold());Text("\(quizCorrect) / \(questions.count)").font(.system(size:52,weight:.bold,design:.rounded)).foregroundStyle(theme.accent)
                    Button("Play again"){quizIndex=0;quizCorrect=0;selectedAnswer=nil;quizFinished=false}.buttonStyle(.borderedProminent)
                } else {
                    let question=questions[min(quizIndex,questions.count-1)]
                    Text("QUESTION \(quizIndex+1) OF \(questions.count)").font(.caption.bold()).foregroundStyle(theme.accent)
                    ProgressView(value:Double(quizIndex),total:Double(questions.count)).tint(theme.accent)
                    Text(question[0]).font(.title2.bold())
                    ForEach(Array(question.dropFirst()).sorted(),id:\.self){answer in
                        Button{
                            guard selectedAnswer==nil else{return};selectedAnswer=answer;if answer==question[1]{quizCorrect+=1}
                        }label:{HStack{Text(answer).foregroundStyle(.white);Spacer();if selectedAnswer != nil && answer==question[1]{Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)}else if selectedAnswer==answer{Image(systemName:"xmark.circle.fill").foregroundStyle(.red)}}.padding(12).background(theme.accent.opacity(0.08),in:RoundedRectangle(cornerRadius:12))}
                        .buttonStyle(.plain).disabled(selectedAnswer != nil)
                    }
                    if let answer=selectedAnswer{Text(answer==question[1] ? "Correct!":"Correct answer: "+question[1]).foregroundStyle(theme.accent)
                        Button("Continue"){if quizIndex+1>=questions.count{quizFinished=true}else{quizIndex+=1};selectedAnswer=nil}.buttonStyle(.borderedProminent)}
                }
            }
        }
    }
    private func dayKey(_ date:Date)->String{let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="yyyy-MM-dd";return f.string(from:date)}
    private var habits:some View{
        let today=dayKey(Date())
        let done=(state.habitDays ?? [:])[today] ?? []
        let days=(0..<7).reversed().compactMap{Calendar.current.date(byAdding:.day,value:-$0,to:Date())}
        return VStack(spacing:12){
            PreviewStudioCard(theme:theme){
                VStack(alignment:.leading,spacing:13){
                    Text("TODAY").font(.caption.bold()).foregroundStyle(theme.accent)
                    Text("\(done.count) / \(spec.items.count)").font(.system(.largeTitle,design:.rounded).bold())
                    ProgressView(value:Double(done.count),total:Double(max(1,spec.items.count))).tint(theme.accent)
                    HStack(alignment:.bottom,spacing:8){
                        ForEach(days,id:\.self){date in
                            let count=(state.habitDays ?? [:])[dayKey(date)]?.count ?? 0
                            VStack(spacing:5){RoundedRectangle(cornerRadius:6).fill(theme.accent.opacity(count>0 ? 0.85:0.15)).frame(height:8+56*Double(count)/Double(max(1,spec.items.count)));Text(date,format:.dateTime.weekday(.narrow)).font(.caption2).foregroundStyle(.secondary)}.frame(maxWidth:.infinity)
                        }
                    }.frame(height:90,alignment:.bottom)
                    Text("Last seven days").font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(spec.items.indices,id:\.self){i in
                PreviewStudioCard(theme:theme){
                    Button{
                        change{d in var history=d.habitDays ?? [:];var list=history[today] ?? [];if list.contains(i){list.removeAll{$0==i}}else{list.append(i)};history[today]=list;d.habitDays=history}
                    }label:{HStack{Image(systemName:done.contains(i) ? "checkmark.circle.fill":"circle").foregroundStyle(theme.accent).font(.title2);Text(spec.items[i]).foregroundStyle(.white);Spacer()}}.buttonStyle(.plain)
                }
            }
        }
    }
    private func emptyCard(_ title:String,icon:String)->some View{
        PreviewStudioCard(theme:theme){
            VStack(spacing:8){Image(systemName:icon).font(.title).foregroundStyle(theme.accent);Text(title).font(.subheadline).foregroundStyle(.secondary)}
                .frame(maxWidth:.infinity).padding(.vertical,16)
        }
    }
}
struct PreviewStudioRoot:View {
    let spec:PreviewAppSpec
    @StateObject private var store:PreviewStudioStore
    @State private var selected=0
    init(spec:PreviewAppSpec,persist:Bool=true){self.spec=spec;_store=StateObject(wrappedValue:PreviewStudioStore(spec:spec,persist:persist))}
    var body:some View{
        TabView(selection:$selected){
            ForEach(Array(spec.screens.enumerated()),id:\.offset){index,screen in
                NavigationStack{
                    PreviewStudioScreen(spec:screen,theme:spec.theme,id:PreviewStudioStore.key(index,screen.kind),appSummary:index==0 ? spec.summary:"",store:store)
                        .navigationTitle(spec.name).navigationBarTitleDisplayMode(.inline)
                        .toolbarBackground(spec.theme.base,for:.navigationBar).toolbarBackground(.visible,for:.navigationBar)
                }.tag(index)
                 .tabItem{Label(screen.title,systemImage:screen.kind.symbol)}
                 .toolbarBackground(spec.theme.base,for:.tabBar).toolbarBackground(.visible,for:.tabBar)
            }
        }.tint(spec.theme.accent).preferredColorScheme(.dark)
    }
}
