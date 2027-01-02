import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import AVFoundation
import Speech

@main @MainActor struct ThompsonDotApp: App {
    @StateObject private var model=DotModel()
    var body:some Scene {WindowGroup {RootScreen().environmentObject(model).preferredColorScheme(.dark)}}
}
@MainActor final class DotModel: ObservableObject {
    @Published private(set) var db=Notebook()
    @Published var draft=""
    @Published var researchNext=false
    @Published var fileText=""
    @Published var fileName=""
    @Published var busy=false
    @Published var status="Ready"
    @Published var localError=""
    @Published var preferred=UserDefaults.standard.string(forKey:"dotnext.brain") ?? Brain.groq.rawValue {didSet{UserDefaults.standard.set(preferred,forKey:"dotnext.brain")}}
    @Published var groqFree=UserDefaults.standard.bool(forKey:"dotnext.groqFree") {didSet{UserDefaults.standard.set(groqFree,forKey:"dotnext.groqFree")}}
    @Published var routerFree=UserDefaults.standard.bool(forKey:"dotnext.routerFree") {didSet{UserDefaults.standard.set(routerFree,forKey:"dotnext.routerFree")}}
    @Published var memoryContext=UserDefaults.standard.bool(forKey:"dotnext.memoryContext") {didSet{UserDefaults.standard.set(memoryContext,forKey:"dotnext.memoryContext")}}
    @Published var speak=UserDefaults.standard.bool(forKey:"dotnext.speak") {didSet{UserDefaults.standard.set(speak,forKey:"dotnext.speak")}}
    @Published var name=UserDefaults.standard.string(forKey:"dotnext.agentName") ?? "Dot" {didSet{UserDefaults.standard.set(name,forKey:"dotnext.agentName")}}
    @Published var cloudConsent=UserDefaults.standard.bool(forKey:"dotnext.cloudConsent") {didSet{UserDefaults.standard.set(cloudConsent,forKey:"dotnext.cloudConsent")}}
    private var task:Task<Void,Never>?
    private var generation=UUID()
    private let voice=AVSpeechSynthesizer()
    private let url:URL
    init(){
        let dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first!.appendingPathComponent("ThompsonDotNext",isDirectory:true)
        try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var protectedDir=dir;var v=URLResourceValues();v.isExcludedFromBackup=true;try? protectedDir.setResourceValues(v)
        url=dir.appendingPathComponent("notebook.json")
        if FileManager.default.fileExists(atPath:url.path) {
            do{db=try JSONDecoder().decode(Notebook.self,from:Data(contentsOf:url))}
            catch{localError="Local notebook could not load. Changes are paused to avoid overwriting it."}
        }
        db.rollover()
    }
    func persist(){
        guard localError.isEmpty else{return}
        do{try JSONEncoder().encode(db).write(to:url,options:[.atomic,.completeFileProtection])}
        catch{localError="Local save failed. Keep this app open and check available storage."}
    }
    func remaining(_ brain:Brain)->Int {if db.quotaDay != Notebook.day(Date()){return brain.dailyCap};return max(0,brain.dailyCap-db.counts[brain.keyName,default:0])}
    func available(_ b:Brain)->Bool { cloudConsent && (b == .groq ? groqFree : routerFree) && !Vault.load(b).isEmpty }
    func addFact(_ text:String,tag:String="Personal",source:String?=nil){
        let t=AgentCore.bounded(text,1800);guard !t.isEmpty,localError.isEmpty else{return}
        guard db.memory.count<400 else{status="Memory is full. Export or delete entries first.";return}
        db.memory.insert(Fact(text:t,tag:AgentCore.bounded(tag,50),source:source),at:0)
        persist()
    }
    func exportNotebook()->String{
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        return (try? encoder.encode(db)).flatMap{String(data:$0,encoding:.utf8)} ?? ""
    }
    func deleteFact(_ id:UUID){db.memory.removeAll{$0.id==id};persist()}
    func addTodo(_ text:String,due:Date?=nil){
        let t=AgentCore.bounded(text,500);guard !t.isEmpty else{return}
        db.todos.insert(Todo(text:t,due:due),at:0);persist()
    }
    func toggleTodo(_ id:UUID){if let i=db.todos.firstIndex(where:{$0.id==id}){db.todos[i].done.toggle();persist()}}
    func deleteTodo(_ id:UUID){db.todos.removeAll{$0.id==id};UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[id.uuidString]);persist()}
    func schedule(_ id:UUID) async {
        guard let item=db.todos.first(where:{$0.id==id}),let date=item.due,date>Date() else{status="Choose a future reminder time.";return}
        do{
            let center=UNUserNotificationCenter.current()
            guard try await center.requestAuthorization(options:[.alert,.sound]) else{status="Notification access declined.";return}
            let c=UNMutableNotificationContent();c.title="Thompson Dot";c.body=item.text;c.sound = .default
            let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,date.timeIntervalSinceNow),repeats:false)
            try await center.add(UNNotificationRequest(identifier:id.uuidString,content:c,trigger:trigger));status="Local reminder scheduled."
        }catch{status="Reminder could not be scheduled."}
    }
    func append(_ message:Chat){db.chats.append(message);if db.chats.count>320{db.chats=Array(db.chats.suffix(320))};persist()}
    func clearChat(){guard !busy else{return};db.chats=[];persist()}
    func cancel(){
        generation=UUID();task?.cancel();task=nil;busy=false;voice.stopSpeaking(at:.immediate);status="Stopped"
    }
    func readFile(_ url:URL){
        guard url.startAccessingSecurityScopedResource() else{status="Unable to open file.";return}
        defer{url.stopAccessingSecurityScopedResource()}
        do{
            let info=try url.resourceValues(forKeys:[.fileSizeKey]);guard (info.fileSize ?? Int.max)<=150_000 else{status="Choose a text file under 150 KB.";return}
            let d=try Data(contentsOf:url);guard d.count<=150_000,let text=String(data:d,encoding:.utf8) else{status="Choose a UTF-8 text, Markdown or code file.";return}
            fileText=AgentCore.bounded(text,6000);fileName=url.lastPathComponent;status="File attached to next cloud question only."
        }catch{status="Couldn't read this file."}
    }
    func send(){
        let text=AgentCore.bounded(draft,4000);guard !text.isEmpty,!busy,localError.isEmpty else{return}
        let useResearch=researchNext || text.lowercased().hasPrefix("/research ")
        let q=text.lowercased().hasPrefix("/research ") ? String(text.dropFirst(10)):text
        let file=fileText.isEmpty ? nil : fileText
        let history=db.chats,mem=db.memory,useMemory=memoryContext
        let lower=text.lowercased()
        draft="";researchNext=false;fileText="";fileName=""
        append(Chat(mine:true,text:text))
        if lower.hasPrefix("/remember ") || lower.hasPrefix("remember that ") {
            let before=db.memory.count
            addFact(String(text.dropFirst(lower.hasPrefix("/remember ") ? 10:14)))
            reply(db.memory.count>before ? "Saved to your local memory.":"Nothing saved: check memory capacity.",model:"Local");return
        }
        if lower.hasPrefix("/note "){addFact(String(text.dropFirst(6)),tag:"Note");reply("Saved to your notebook.",model:"Local");return}
        if lower.hasPrefix("/todo "){addTodo(String(text.dropFirst(6)));reply("Added to your tasks.",model:"Local");return}
        let expr=lower.hasPrefix("/calc ") ? String(text.dropFirst(6)):text
        if let v=AgentCore.calculate(expr),expr.contains(where:{$0.isNumber}) {
            reply("Result: "+String(format:"%.12g",v),model:"Local calculator");return
        }
        if lower.hasPrefix("/calc "){reply("Enter an arithmetic expression such as /calc (12+8)*3.",model:"Local calculator");return}
        let order=preferred==Brain.router.rawValue ? [Brain.router,.groq]:[Brain.groq,.router]
        let brains=order.filter{available($0)}
        guard useResearch || !brains.isEmpty else{reply("No free AI is connected. Open Settings, add a free API key and confirm the free plan. Local tools still work.",model:"Local");return}
        generation=UUID();let ticket=generation
        busy=true;status=useResearch ? "Searching public references…":"Thinking…"
        task=Task {
            var sources:[Source]=[]
            if useResearch{
                do{sources=try await DotService.research(q)}
                catch{if !Task.isCancelled && ticket==generation{status="Public search unavailable; continuing without sources."}}
            }
            guard !Task.isCancelled,ticket==generation else{return}
            if brains.isEmpty {
                reply(sources.isEmpty ? "No public references returned. Try another search or connect a free AI." : "Public reference search results. Open the sources below.",model:"Wikipedia search",sources:sources)
                busy=false;status="Ready";return
            }
            let payload=AgentCore.context(q,history:history,memory:mem,useMemory:useMemory,sources:sources,file:file)
            var errors:[String]=[]
            for brain in brains {
                guard !Task.isCancelled,ticket==generation else{return}
                guard available(brain),db.reserve(brain) else {errors.append(brain.rawValue+": local daily limit reached.");continue}
                persist();status="Thinking with "+brain.rawValue
                do{
                    let (answer,tokens)=try await DotService.ask(brain,key:Vault.load(brain),messages:payload)
                    guard !Task.isCancelled,ticket==generation else{return}
                    db.recordUsage(brain,tokens)
                    reply(answer,model:brain.rawValue,sources:sources);status="Ready";busy=false;return
                }catch{
                    if Task.isCancelled || ticket != generation{return}
                    let reason=error.localizedDescription
                    errors.append(brain.rawValue+": "+reason)
                    if reason.contains("nonzero provider cost") {
                        routerFree=false;status="Stopped: unexpected provider cost.";break
                    }
                }
            }
            guard !Task.isCancelled,ticket==generation else{return}
            reply("No free AI answer available.\n"+errors.joined(separator:"\n"),model:"Local status",sources:sources);busy=false;status="Free providers unavailable"
        }
    }
    func reply(_ answer:String,model:String,sources:[Source]=[]){
        append(Chat(mine:false,text:answer,sources:sources,model:model))
        if speak && !answer.isEmpty {
            voice.stopSpeaking(at:.immediate);let speech=AVSpeechUtterance(string:String(answer.prefix(2500)));speech.voice=AVSpeechSynthesisVoice(language:"en-GB");voice.speak(speech)
        }
    }
}
@MainActor struct RootScreen:View {
    @EnvironmentObject var model:DotModel
    @Environment(\.scenePhase) var phase
    var body:some View {
        TabView{
            ChatScreen().tabItem{Label("Dot",systemImage:"sparkles")}
            MemoryScreen().tabItem{Label("Memory",systemImage:"brain.head.profile")}
            ToolsScreen().tabItem{Label("Tools",systemImage:"checklist")}
            ConfigScreen().tabItem{Label("Settings",systemImage:"gearshape")}
        }
        .tint(.cyan)
        .onChange(of:phase){new in if new != .active{model.cancel()}}
    }
}
struct DotOrb:View {
    var busy:Bool
    var body:some View {
        ZStack {
            Circle().fill(.cyan.opacity(0.16)).frame(width:90,height:90).blur(radius:20)
            Circle().fill(RadialGradient(colors:[.white,.cyan,.blue,.purple,.black],center:.topLeading,startRadius:0,endRadius:65))
                .frame(width:66,height:66).overlay(Circle().strokeBorder(.white.opacity(0.7),lineWidth:1.5))
                .shadow(color:.cyan.opacity(0.4),radius:13)
            Image(systemName:busy ? "ellipsis" : "sparkles").font(.system(size:28,weight:.semibold)).foregroundStyle(.white).shadow(radius:2)
        }.frame(width:80,height:80).accessibilityLabel(busy ? "Working":"Ready")
    }
}
@MainActor struct ChatScreen:View {
    @EnvironmentObject var model:DotModel
    @StateObject private var listener=VoiceInput()
    @State private var picking=false
    @State private var clear=false
    @FocusState private var composing:Bool
    @Environment(\.scenePhase) var phase
    var body:some View {
        NavigationStack{
            VStack(spacing:10){
                HStack(spacing:12){
                    DotOrb(busy:model.busy)
                    VStack(alignment:.leading,spacing:3){
                        Text("THOMPSON").font(.caption.weight(.semibold)).tracking(4).foregroundStyle(.cyan)
                        Text(model.name).font(.title2.bold())
                        Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    };Spacer();Text("£0").font(.headline.monospacedDigit()).foregroundStyle(.green).padding(10).background(.green.opacity(0.12),in:Capsule())
                }.padding(.horizontal)
                if !model.localError.isEmpty {Text(model.localError).font(.caption).foregroundStyle(.orange)}
                ScrollViewReader{proxy in
                    ScrollView{
                        LazyVStack(spacing:14){
                            if model.db.chats.isEmpty {
                                VStack(alignment:.leading,spacing:12){
                                    Text("Your personal AI").font(.title.bold())
                                    Text("Ask a question, research a topic, plan a project, write code or save something to memory. Connect a free provider in Settings first.").foregroundStyle(.secondary)
                                    ForEach(["Research the latest developments in AR glasses","Plan an iPhone app","What are the pros and cons of Swift?","/calc 12*8"],id:\.self){s in
                                        Button { model.draft=s; if s.hasPrefix("Research"){model.researchNext=true} } label:{ HStack{Text(s).font(.subheadline);Spacer();Image(systemName:"arrow.up.left")}.padding(12).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:14)) }
                                    }
                                }.padding()
                            }
                            ForEach(model.db.chats){m in bubble(m).id(m.id)}
                        }.padding()
                    }.scrollDismissesKeyboard(.interactively).simultaneousGesture(TapGesture().onEnded{composing=false}).onChange(of:model.db.chats.count){_ in if let id=model.db.chats.last?.id{withAnimation(.easeOut(duration:0.2)){proxy.scrollTo(id,anchor:.bottom)}}}
                }
                if !model.fileName.isEmpty{HStack{Label(model.fileName,systemImage:"doc");Spacer();Button("Remove"){model.fileName="";model.fileText=""}}.font(.caption).padding(.horizontal)}
                if listener.active { Text(listener.partial.isEmpty ? "Listening locally…":listener.partial).font(.caption).foregroundStyle(.cyan).padding(.horizontal) }
                if !listener.error.isEmpty {Text(listener.error).font(.caption).foregroundStyle(.orange)}
                HStack{
                    Button {composing=false;picking=true} label:{Image(systemName:"paperclip").font(.title3)}
                    Toggle(isOn:$model.researchNext){Label("Research",systemImage:"globe")}.toggleStyle(.button).font(.caption)
                    Spacer()
                    Button(listener.active ? "Stop mic":"Mic"){composing=false;if listener.active{listener.finish()}else{listener.start()}}.buttonStyle(.bordered).disabled(model.busy)
                    Button("Hey Dot"){composing=false;listener.start(wake:true)}.font(.caption).disabled(model.busy||listener.active)
                }.padding(.horizontal)
                HStack(alignment:.bottom){
                    TextField("Ask anything…",text:$model.draft,axis:.vertical).focused($composing).lineLimit(1...5).padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:18))
                    Button{composing=false;if model.busy{model.cancel()}else{listener.stop();model.send()}}label:{Image(systemName:model.busy ? "stop.circle.fill":"arrow.up.circle.fill").font(.system(size:36))}
                        .disabled(!model.busy && model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.padding(.horizontal).padding(.bottom,8)
            }
            .background(LinearGradient(colors:[Color(red:0.035,green:0.06,blue:0.12),.black],startPoint:.topLeading,endPoint:.bottomTrailing))
            .toolbar{ToolbarItem(placement:.navigationBarTrailing){Button{composing=false;clear=true}label:{Image(systemName:"square.and.pencil")}.disabled(model.busy)};ToolbarItemGroup(placement:.keyboard){Spacer();Button("Done"){composing=false}}}
            .confirmationDialog("Clear this chat? Saved memory and tasks stay.",isPresented:$clear){Button("Clear chat",role:.destructive){model.clearChat()}}
            .fileImporter(isPresented:$picking,allowedContentTypes:[.plainText,.text,.sourceCode],allowsMultipleSelection:false){result in
                if case .success(let urls)=result,let url=urls.first{model.readFile(url)}
            }
            .onChange(of:listener.finished){result in if !result.isEmpty{model.draft=result}}
            .onChange(of:phase){p in if p != .active{composing=false;listener.stop()}}
            .onDisappear{composing=false;listener.stop()}
        }
    }
    private func bubble(_ m:Chat)->some View {
        VStack(alignment:.leading,spacing:8){
            Text(m.text).font(.body).textSelection(.enabled)
            if let name=m.model{Text(name).font(.caption2).foregroundStyle(.secondary)}
            ForEach(m.sources){s in
                VStack(alignment:.leading,spacing:5){
                    if let u=URL(string:s.url){Link(destination:u){Label(s.title,systemImage:"arrow.up.right.square").font(.subheadline.bold())}}
                    Text(s.excerpt).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                    Button("Save reference"){model.addFact(s.title+"\n"+s.excerpt,tag:"Research",source:s.url)}.font(.caption)
                }.padding(9).background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:10))
            }
            if !m.mine{HStack{Button("Remember"){model.addFact(m.text,tag:"Answer")}.font(.caption2);ShareLink(item:m.text).font(.caption2)}}
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
            .background(m.mine ? Color.blue.opacity(0.21):Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:18))
            .padding(.leading,m.mine ? 36:0).padding(.trailing,m.mine ? 0:12)
    }
}
@MainActor struct MemoryScreen:View {
    @EnvironmentObject var model:DotModel
    @State private var query=""
    @State private var note=""
    @State private var tag="Personal"
    private enum Field:Hashable{case note,tag}
    @FocusState private var focus:Field?
    var body:some View {
        NavigationStack{List {
            Section("Private local notebook"){
                Text("Save personal preferences, notes, project knowledge and public references. Only relevant entries are included in cloud chats if memory sharing is enabled.").font(.caption).foregroundStyle(.secondary)
                TextField("What should Dot remember?",text:$note,axis:.vertical).focused($focus,equals:.note).lineLimit(1...4)
                TextField("Category",text:$tag).focused($focus,equals:.tag).submitLabel(.done).onSubmit{focus=nil}
                Button("Save memory"){focus=nil;model.addFact(note,tag:tag);note=""}.disabled(note.trimmingCharacters(in:.whitespaces).isEmpty)
                ShareLink(item:model.exportNotebook()){Label("Export private notebook",systemImage:"square.and.arrow.up")}
            }
            Section("Saved · \(model.db.memory.count)"){
                ForEach(model.db.memory.filter{query.isEmpty || ($0.text+" "+$0.tag).localizedCaseInsensitiveContains(query)}){f in
                    VStack(alignment:.leading,spacing:5){Text(f.tag).font(.caption.bold()).foregroundStyle(.cyan);Text(f.text).textSelection(.enabled);if let url=f.source,let u=URL(string:url){Link("Source",destination:u).font(.caption)};Text(f.date.formatted(date:.abbreviated,time:.omitted)).font(.caption2).foregroundStyle(.secondary)}
                    .swipeActions{Button("Delete",role:.destructive){model.deleteFact(f.id)}}
                }
            }
        }.scrollDismissesKeyboard(.interactively).navigationTitle("Memory").searchable(text:$query).toolbar{ToolbarItemGroup(placement:.keyboard){Spacer();Button("Done"){focus=nil}}}.onDisappear{focus=nil}}
    }
}
@MainActor struct ToolsScreen:View {
    @EnvironmentObject var model:DotModel
    @State private var todo=""
    @State private var reminder=false
    @State private var due=Date().addingTimeInterval(3600)
    @State private var arithmetic=""
    @State private var calc=""
    private enum Field:Hashable{case arithmetic,todo}
    @FocusState private var focus:Field?
    var body:some View {
        NavigationStack{Form {
            Section("Calculator · works offline"){
                TextField("e.g. (12+8)*3",text:$arithmetic).focused($focus,equals:.arithmetic).submitLabel(.done).onSubmit{focus=nil}
                Button("Calculate"){focus=nil;calc=AgentCore.calculate(arithmetic).map{String(format:"%.12g",$0)} ?? "Invalid expression"}
                if !calc.isEmpty{Text(calc).font(.title2.monospacedDigit()).foregroundStyle(.cyan)}
            }
            Section("Tasks & reminders"){
                TextField("New task",text:$todo).focused($focus,equals:.todo).submitLabel(.done).onSubmit{focus=nil}
                Toggle("Set reminder",isOn:$reminder)
                if reminder{DatePicker("When",selection:$due,in:Date()...)}
                Button("Add task"){focus=nil;model.addTodo(todo,due:reminder ? due:nil);todo=""}.disabled(todo.trimmingCharacters(in:.whitespaces).isEmpty)
                ForEach(model.db.todos){item in
                    VStack(alignment:.leading,spacing:6){Button{model.toggleTodo(item.id)}label:{Label(item.text,systemImage:item.done ? "checkmark.circle.fill":"circle").strikethrough(item.done)}
                        if let d=item.due{Text(d.formatted()).font(.caption).foregroundStyle(.secondary);Button("Schedule local notification"){Task{await model.schedule(item.id)}}.font(.caption)}
                    }.swipeActions{Button("Delete",role:.destructive){model.deleteTodo(item.id)}}
                }
            }
            Section("Agent commands"){
                Text("/calc 12*8\n/remember My preference\n/note Project idea\n/todo Test my build\n/research Swift language")
                Text("Research searches public Wikipedia references, not the whole web. Code can be drafted and shared, not executed on iOS. Tasks are local, not continuous background jobs.").font(.caption).foregroundStyle(.secondary)
            }
        }.scrollDismissesKeyboard(.interactively).navigationTitle("Tools").toolbar{ToolbarItemGroup(placement:.keyboard){Spacer();Button("Done"){focus=nil}}}.onDisappear{focus=nil}}
    }
}
@MainActor struct ConfigScreen:View {
    @EnvironmentObject var model:DotModel
    @State private var groq=""
    @State private var router=""
    @State private var saved=""
    private enum Field:Hashable{case name,groq,router}
    @FocusState private var focus:Field?
    var body:some View {
        NavigationStack{Form{
            Section("Personal AI"){
                TextField("Assistant name",text:$model.name).focused($focus,equals:.name).submitLabel(.done).onSubmit{focus=nil}
                Picker("Preferred brain",selection:$model.preferred){ForEach(Brain.allCases){b in Text(b.rawValue).tag(b.rawValue)}}
                Toggle("Read answers aloud",isOn:$model.speak)
            }
            Section("Zero-cost cloud access"){
                Text("No paid services, no payment details, no automatic upgrades. Use only API keys from accounts with no paid billing enabled. Local daily request caps are conservative; provider quotas may be lower.").font(.caption).foregroundStyle(.secondary)
                Toggle("Allow sending chat to configured cloud AIs",isOn:$model.cloudConsent)
                Toggle("Include relevant local memories",isOn:$model.memoryContext)
                Text("When enabled, a question and recent chat context are sent to your selected provider, and may be sent to the other enabled provider if the first fails. Memory is opt-in. An attached text file is sent only with the next cloud request. Check each provider's data policy; do not share secrets.").font(.caption)
                Link("Get a free Groq API key",destination:URL(string:"https://console.groq.com/keys")!)
                SecureField("Groq key (device Keychain)",text:$groq).focused($focus,equals:.groq).submitLabel(.done).onSubmit{focus=nil}.textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("I confirm Groq is a free-only account",isOn:$model.groqFree)
                Button("Save Groq key"){focus=nil;if Vault.save(.groq,groq){groq="";saved="Groq key saved locally"}else{saved="Keychain save failed"}}.disabled(groq.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Text("Groq: \(model.remaining(.groq)) local requests remaining today · "+(Vault.load(.groq).isEmpty ? "no key":"key stored")).font(.caption)
                Link("Get a free OpenRouter API key",destination:URL(string:"https://openrouter.ai/keys")!)
                SecureField("OpenRouter key (device Keychain)",text:$router).focused($focus,equals:.router).submitLabel(.done).onSubmit{focus=nil}.textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("I confirm OpenRouter is a free-only account",isOn:$model.routerFree)
                Button("Save OpenRouter key"){focus=nil;if Vault.save(.router,router){router="";saved="OpenRouter key saved locally"}else{saved="Keychain save failed"}}.disabled(router.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Text("OpenRouter: \(model.remaining(.router)) local requests remaining today · "+(Vault.load(.router).isEmpty ? "no key":"key stored")).font(.caption)
                if !saved.isEmpty{Text(saved).foregroundStyle(.cyan).font(.caption)}
            }
            Section("Privacy"){
                Text("Keychain stores keys on this device. Notebook uses iOS file protection and is excluded from backup. Voice input requires an available on-device speech recogniser; 20-second foreground sessions only. No always-on listening, background AI or external app control.").font(.caption)
                Button("Forget Groq key",role:.destructive){_ = Vault.save(.groq,"");model.groqFree=false;saved="Groq key removed"}
                Button("Forget OpenRouter key",role:.destructive){_ = Vault.save(.router,"");model.routerFree=false;saved="OpenRouter key removed"}
                Text("Notebook export contains local conversations, notes and tasks. No API keys. Keep exports private.").font(.caption)
                Text("Thompson Dot 1.0.1 · Independent build").font(.caption).foregroundStyle(.secondary)
            }
        }.scrollDismissesKeyboard(.interactively).navigationTitle("Settings").toolbar{ToolbarItemGroup(placement:.keyboard){Spacer();Button("Done"){focus=nil}}}.onDisappear{focus=nil}}
    }
}
