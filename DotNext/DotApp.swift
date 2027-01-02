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
    @Published var selectedTab=0
    @Published var autoWeb=UserDefaults.standard.object(forKey:"dotnext.autoWeb") as? Bool ?? true {didSet{UserDefaults.standard.set(autoWeb,forKey:"dotnext.autoWeb")}}
    @Published var webKeyConfirmed=UserDefaults.standard.bool(forKey:"dotnext.webKeyConfirmed") {didSet{UserDefaults.standard.set(webKeyConfirmed,forKey:"dotnext.webKeyConfirmed")}}
    @Published var webStatus="Free public web research ready"
    @Published private(set) var webQuota=WebQuota()
    @Published private(set) var webKeyRevision=0
    func saveWebKey(_ key:String,confirmed:Bool,allowFallback:Bool)->Bool {
        guard confirmed else{webStatus="Confirm a free-only Tavily account without billing first.";return false}
        do{try WebSearchKey.save(key,allowFallback:allowFallback);webKeyConfirmed=true;webKeyRevision+=1;webStatus="Free search key stored locally.";return true}
        catch{webStatus=error.localizedDescription;return false}
    }
    func forgetWebKey(){WebSearchKey.forget();webKeyConfirmed=false;webKeyRevision+=1;webStatus="Keyless research selected."}
    func reserveWeb()->Bool {
        let allowed=webQuota.reserve()
        if let data=try? JSONEncoder().encode(webQuota){UserDefaults.standard.set(data,forKey:"dotnext.webQuota")}
        return allowed
    }
    @Published var setupResult=""
    @Published var setupBusy=false
    @Published private(set) var usingLocal=false
    @Published var localEnabled=UserDefaults.standard.object(forKey:"dotnext.localEnabled") as? Bool ?? true {didSet{UserDefaults.standard.set(localEnabled,forKey:"dotnext.localEnabled")}}
    @Published var preferLocal=UserDefaults.standard.bool(forKey:"dotnext.preferLocal") {didSet{UserDefaults.standard.set(preferLocal,forKey:"dotnext.preferLocal")}}
    @Published private(set) var keyRevision=0
    private var setupTask:Task<Void,Never>?
    private var setupTicket=UUID()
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
        if let data=UserDefaults.standard.data(forKey:"dotnext.webQuota"),let old=try? JSONDecoder().decode(WebQuota.self,from:data){webQuota=old}
    }
    func persist(){
        guard localError.isEmpty else{return}
        do{try JSONEncoder().encode(db).write(to:url,options:[.atomic,.completeFileProtection])}
        catch{localError="Local save failed. Keep this app open and check available storage."}
    }
    func remaining(_ brain:Brain)->Int {if db.quotaDay != Notebook.day(Date()){return brain.dailyCap};return max(0,brain.dailyCap-db.counts[brain.keyName,default:0])}
    var localReady:Bool {localEnabled && LocalIntelligence.available}
    func available(_ b:Brain)->Bool { cloudConsent && (b == .groq ? groqFree : routerFree) && !Vault.load(b).isEmpty }
    func connectionHint(_ b:Brain)->String {
        if Vault.load(b).isEmpty{return Vault.location(b)}
        if !(b == .groq ? groqFree:routerFree){return "Key stored; free-only confirmation is off"}
        if !cloudConsent{return "Key stored; cloud chat permission is off"}
        return Vault.location(b)+" · enabled"
    }
    func designStudio(_ prompt:String,current:StudioSpec?) async throws->StudioSpec {
        guard available(.router),!busy,!setupBusy,localError.isEmpty else{throw StudioError.message("Configure free OpenRouter in Settings first, and finish other AI work.")}
        let key=Vault.load(.router)
        let input=try AppStudioService.designInput(prompt,current:current)
        guard ProcessInfo.processInfo.thermalState == .nominal else{throw StudioError.message("Wait for iPhone to cool.")}
        var req=URLRequest(url:URL(string:"https://openrouter.ai/api/v1/key")!)
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        let (data,http)=try await DotService.request(req)
        guard http.statusCode==200,let object=try JSONSerialization.jsonObject(with:data) as? [String:Any],let info=object["data"] as? [String:Any],let cap=info["limit"] as? NSNumber,cap.doubleValue==0 else{throw StudioError.message("A verified OpenRouter $0 key limit is required. No design request sent.")}
        try Task.checkCancellation()
        guard available(.router),Vault.load(.router)==key,db.reserve(.router) else{throw StudioError.message("Free AI not available or daily quota reached.")}
        persist()
        let (answer,tokens)=try await DotService.ask(.router,key:key,messages:[["role":"system","content":AppStudioService.designInstructions],["role":"user","content":input]])
        db.recordUsage(.router,tokens);persist();try Task.checkCancellation()
        return try StudioCore.decode(answer)
    }
    func connect(_ b:Brain,key:String,consented:Bool,allowFallback:Bool)->Bool {
        guard consented,!setupBusy,!busy else{return false}
        do {
            let candidate=key.trimmingCharacters(in:.whitespacesAndNewlines)
            if !candidate.isEmpty{setupResult=try Vault.store(b,candidate,allowFallback:allowFallback);keyRevision+=1}
            let stored=Vault.load(b)
            guard AgentCore.validKey(stored,for:b) else{throw DotError.message("No complete API key is stored. Paste the full key from your provider.")}
            if b == .router {routerFree=true}else{groqFree=true}
            preferred=b.rawValue;cloudConsent=true
            setupBusy=true;let ticket=UUID();setupTicket=ticket
            setupResult="Key saved. Checking "+b.rawValue+"…"
            setupTask=Task{
                do{
                    let validation=try await DotService.validate(b,key:stored)
                    guard !Task.isCancelled,setupTicket==ticket else{return}
                    setupResult=validation+" Testing a free reply…"
                    guard db.reserve(b) else{setupResult=validation+" Local daily request cap reached.";setupBusy=false;return}
                    persist()
                    let (answer,tokens)=try await DotService.ask(b,key:stored,messages:[["role":"user","content":"Reply with one word: READY"]])
                    guard !Task.isCancelled,setupTicket==ticket else{return}
                    db.recordUsage(b,tokens);persist()
                    setupResult="Connected ✓ "+b.rawValue+" responded: "+AgentCore.bounded(answer,80);status="Free AI connected"
                }catch{
                    guard !Task.isCancelled,setupTicket==ticket else{return}
                    if error.localizedDescription.contains("nonzero provider cost"){routerFree=false}
                    setupResult="Connection test: "+error.localizedDescription;status="Connection needs attention"
                }
                setupBusy=false
            }
            return true
        }catch{setupResult=error.localizedDescription;return false}
    }
    func forget(_ b:Brain){let removed=Vault.forget(b);if b == .router{routerFree=false}else{groqFree=false};keyRevision+=1;setupResult=removed ? "Key removed locally.":"Could not confirm all key storage removed."}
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
        generation=UUID();task?.cancel();task=nil;busy=false;setupTicket=UUID();setupTask?.cancel();setupTask=nil;setupBusy=false;usingLocal=false;voice.stopSpeaking(at:.immediate);status="Stopped"
    }
    func readFile(_ url:URL){
        guard url.startAccessingSecurityScopedResource() else{status="Unable to open file.";return}
        defer{url.stopAccessingSecurityScopedResource()}
        do{
            let info=try url.resourceValues(forKeys:[.fileSizeKey]);guard (info.fileSize ?? Int.max)<=150_000 else{status="Choose a text file under 150 KB.";return}
            let d=try Data(contentsOf:url);guard d.count<=150_000,let text=String(data:d,encoding:.utf8) else{status="Choose a UTF-8 text, Markdown or code file.";return}
            fileText=AgentCore.bounded(text,6000);fileName=url.lastPathComponent;status="File attached to next AI question only."
        }catch{status="Couldn't read this file."}
    }
    func send(){
        let text=AgentCore.bounded(draft,4000);guard !text.isEmpty,!busy,!setupBusy,localError.isEmpty else{return}
        let manualResearch=researchNext || text.lowercased().hasPrefix("/research ")
        let q=text.lowercased().hasPrefix("/research ") ? String(text.dropFirst(10)):text
        let useResearch=manualResearch || (autoWeb && WebCore.shouldAutoSearch(q))
        let publicLink=WebCore.suppliedURL(q)
        let mentionsURL=q.lowercased().contains("https://") || q.lowercased().contains("http://")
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
        if mentionsURL && publicLink==nil {
            reply("I can read public HTTPS webpages, but not URLs with credentials, private addresses, or access tokens. Paste a public webpage address without private query parameters.",model:"Local");return
        }
        let order=preferred==Brain.router.rawValue ? [Brain.router,.groq]:[Brain.groq,.router]
        let brains=order.filter{available($0)}
        let wantsFixtures=FixtureCore.requested(q)
        let wantsWeather=WeatherCore.request(q) != .unrelated
        let wantsWeb=useResearch || publicLink != nil || wantsFixtures || wantsWeather
        guard wantsWeb || localReady || !brains.isEmpty else{
            let details=Brain.allCases.map{b in b.rawValue+": "+connectionHint(b)}.joined(separator:"\n")
            reply("No AI brain is ready. "+LocalIntelligence.status+" Tap Connect free AI to set up cloud chat, or use Research for a public reference answer.\n"+details,model:"Local");return
        }
        generation=UUID();let ticket=generation
        busy=true;status=wantsFixtures ? "Checking official football data…" : wantsWeather ? "Checking weather…" : wantsWeb ? "Researching the public web…":"Thinking…"
        task=Task {
            var sources:[Source]=[]
            var webError=""
            if wantsFixtures {
                do{
                    if let (answer,evidence)=try await DotService.fixtures(q){
                        guard !Task.isCancelled,ticket==generation else{return}
                        reply(answer,model:"Live Premier League data",sources:evidence);status="Ready";busy=false;return
                    }
                }catch{
                    guard !Task.isCancelled,ticket==generation else{return}
                    webError="Official Premier League feed unavailable."
                }
            }
            if wantsWeather {
                do{
                    if let (answer,evidence)=try await WeatherService.answer(q){
                        guard !Task.isCancelled,ticket==generation else{return}
                        reply(answer,model:"Live weather data",sources:evidence);status="Ready";busy=false;return
                    }
                }catch{
                    guard !Task.isCancelled,ticket==generation else{return}
                    webError="Weather feed unavailable."
                }
            }
            if let url=publicLink {
                if reserveWeb(){
                    do{sources=try await WebService.read(url)}
                    catch{webError=error.localizedDescription}
                }else{webError="Local free web research cap reached."}
                guard !Task.isCancelled,ticket==generation else{return}
                if sources.isEmpty{reply("I couldn't read that public page. "+webError,model:"Web reader status");status="Source unavailable";busy=false;return}
            } else if wantsWeb {
                if WebCore.safeQuery(q) {
                    if reserveWeb(){
                        let key=webKeyConfirmed ? WebSearchKey.fetch():nil
                        do{sources=try await WebService.search(q,key:key);webStatus="Public web search returned "+String(sources.count)+" sources."}
                        catch{webError=error.localizedDescription;webStatus=webError}
                    }else{webError="Local free web research cap reached."}
                    guard !Task.isCancelled,ticket==generation else{return}
                    if sources.isEmpty && !WebCore.isCurrent(q) && !wantsFixtures && !wantsWeather {
                        do{sources=try await DotService.research(q);status="Using public reference fallback…"}
                        catch{webError+=" Wikipedia fallback unavailable."}
                    }
                }else{webError="Question not sent to public search because it appears private or contains unsupported material."}
                guard !Task.isCancelled,ticket==generation else{return}
                if sources.isEmpty && (WebCore.isCurrent(q)||wantsFixtures||wantsWeather){
                    reply("I couldn't verify the live information from available free sources. "+webError+" I won't guess. Try again later, or connect a free Tavily search key in Settings.",model:"Live research status")
                    status="Live source unavailable";busy=false;return
                }
            }
            guard !Task.isCancelled,ticket==generation else{return}
            var errors:[String]=[]
            // If preferred or no configured cloud, try private Apple Intelligence first.
            var attemptedLocal=false
            if preferLocal || brains.isEmpty {
                attemptedLocal=true
                if localReady {
                    do{
                        usingLocal=true;status="Thinking on this iPhone…"
                        let answer=try await LocalIntelligence.answer(question:q,history:history,memory:mem,useMemory:useMemory,sources:sources,file:file)
                        usingLocal=false
                        guard !Task.isCancelled,ticket==generation else{return}
                        reply(answer,model:"Apple Intelligence · on-device",sources:sources);status="Ready";busy=false;return
                    }catch{
                        guard !Task.isCancelled,ticket==generation else{return}
                        usingLocal=false;errors.append("On-device AI: "+error.localizedDescription)
                    }
                }
            }
            let payload=AgentCore.context(q,history:history,memory:mem,useMemory:useMemory,sources:sources,file:file)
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
                    if reason.contains("nonzero provider cost") {routerFree=false;status="Stopped: unexpected provider cost.";break}
                }
            }
            guard !Task.isCancelled,ticket==generation else{return}
            if !attemptedLocal && localReady {
                do{
                    usingLocal=true;status="Using private on-device AI…"
                    let answer=try await LocalIntelligence.answer(question:q,history:history,memory:mem,useMemory:useMemory,sources:sources,file:file)
                    usingLocal=false
                    guard !Task.isCancelled,ticket==generation else{return}
                    reply(answer,model:"Apple Intelligence · on-device",sources:sources);busy=false;status="Ready";return
                }catch{
                    guard !Task.isCancelled,ticket==generation else{return}
                    usingLocal=false;errors.append("On-device AI: "+error.localizedDescription)
                }
            }
            guard !Task.isCancelled,ticket==generation else{return}
            if !sources.isEmpty{
                reply(AgentCore.referenceAnswer(q,sources:sources),model:"Reference extracts · no AI available",sources:sources);status="Reference answer"
            } else {
                let reason=errors.isEmpty ? LocalIntelligence.status:errors.joined(separator:"\n")
                reply("I couldn't generate an answer. "+reason+" You can enable Apple Intelligence if supported, connect a free cloud key, or try Research for a public-reference query.",model:"Local status")
                status="AI unavailable"
            }
            busy=false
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
        TabView(selection:$model.selectedTab){
            ChatScreen().tabItem{Label("Dot",systemImage:"sparkles")}.tag(0)
            MemoryScreen().tabItem{Label("Memory",systemImage:"brain.head.profile")}.tag(1)
            ToolsScreen().tabItem{Label("Tools",systemImage:"checklist")}.tag(2)
            AppStudioView().tabItem{Label("Studio",systemImage:"hammer.fill")}.tag(4)
            ConfigScreen().tabItem{Label("Settings",systemImage:"gearshape")}.tag(3)
        }
        .tint(.cyan)
        .onChange(of:phase){new in if new != .active{model.cancel()}else{model.objectWillChange.send()}}
        .onReceive(NotificationCenter.default.publisher(for:ProcessInfo.thermalStateDidChangeNotification)){_ in if model.usingLocal && ProcessInfo.processInfo.thermalState != .nominal{model.cancel();model.status="On-device AI stopped for temperature."}}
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
                if model.localReady{Label("Apple Intelligence ready · works offline",systemImage:"checkmark.shield").font(.caption).foregroundStyle(.green)}
                else if !Brain.allCases.contains(where:{model.available($0)}){Text(LocalIntelligence.status).font(.caption).foregroundStyle(.secondary).padding(.horizontal)}
                if model.autoWeb{Label("Smart web search enabled",systemImage:"globe").font(.caption).foregroundStyle(.cyan)}
                if !model.localReady && !Brain.allCases.contains(where:{model.available($0)}){
                    Button{composing=false;model.selectedTab=3}label:{Label("Connect free AI",systemImage:"link.badge.plus").frame(maxWidth:.infinity).padding(10).background(.cyan.opacity(0.15),in:RoundedRectangle(cornerRadius:12))}.padding(.horizontal)
                }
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
                    Toggle(isOn:$model.researchNext){Label("Web",systemImage:"globe")}.toggleStyle(.button).font(.caption)
                    Spacer()
                    Button(listener.active ? "Stop mic":"Mic"){composing=false;if listener.active{listener.finish()}else{listener.start()}}.buttonStyle(.bordered).disabled(model.busy)
                    Button("Hey Dot"){composing=false;listener.start(wake:true)}.font(.caption).disabled(model.busy||listener.active)
                }.padding(.horizontal)
                HStack(alignment:.bottom){
                    TextField("Ask anything…",text:$model.draft,axis:.vertical).focused($composing).lineLimit(1...5).padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:18))
                    Button{composing=false;if model.busy{model.cancel()}else{listener.stop();model.send()}}label:{Image(systemName:model.busy ? "stop.circle.fill":"arrow.up.circle.fill").font(.system(size:36))}
                        .disabled(model.setupBusy || (!model.busy && model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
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
    private func rendered(_ m:Chat)->AttributedString {
        guard !m.mine,var result=try? AttributedString(markdown:m.text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)) else{return AttributedString(m.text)}
        result.link=nil // Only verified source cards are interactive links.
        return result
    }
    private func bubble(_ m:Chat)->some View {
        VStack(alignment:.leading,spacing:8){
            Text(rendered(m)).font(.body).textSelection(.enabled)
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
                Text("Web searches public sources, reads a pasted public HTTPS URL, and automatically uses official football and weather feeds for supported queries. Keyless search is rate-limited; Wikipedia fallback is limited to reference facts. Code can be drafted and shared, not executed on iOS. Tasks are local, not continuous background jobs.").font(.caption).foregroundStyle(.secondary)
            }
        }.scrollDismissesKeyboard(.interactively).navigationTitle("Tools").toolbar{ToolbarItemGroup(placement:.keyboard){Spacer();Button("Done"){focus=nil}}}.onDisappear{focus=nil}}
    }
}
@MainActor struct ConfigScreen:View {
    @EnvironmentObject var model:DotModel
    @State private var provider:Brain = .router
    @State private var key=""
    @State private var confirmed=false
    @State private var allowFallback=false
    @State private var tavilyKey=""
    @State private var tavilyConfirmed=false
    @State private var tavilyFallback=false
    private enum Field:Hashable{case name,key,tavily}
    @FocusState private var focus:Field?
    var body:some View {
        NavigationStack{Form{
            Section("Built-in on-device AI"){
                Label(LocalIntelligence.status,systemImage:LocalIntelligence.available ? "checkmark.shield":"info.circle").font(.callout)
                Toggle("Use local AI when available",isOn:$model.localEnabled)
                Toggle("Prefer private on-device AI",isOn:$model.preferLocal).disabled(!model.localEnabled)
                Button("Refresh device availability"){model.objectWillChange.send()}
                Text("Requires Apple Intelligence enabled on supported iPhone hardware with iOS 26+. No account, key or fees. Cloud models can be stronger; live facts still require real sources.").font(.caption)
            }
            Section("Internet & live research"){
                Toggle("Smart automatic web search",isOn:$model.autoWeb)
                Text("Public questions can automatically go to a free search provider. Only the current public query is sent, not saved memories, chat history, files or credentials. Turn off for private conversations. The Web button searches on demand. Paste a public https:// URL to read it.").font(.caption)
                Text(model.webStatus).font(.caption).foregroundStyle(.cyan)
                Text("Keyless Tavily web search is free but rate-limited. A free account can provide more searches without payment details. No paid search, crawl or upgrade.").font(.caption)
                Link("Optional free Tavily key",destination:URL(string:"https://app.tavily.com")!)
                SecureField("Optional tvly- key",text:$tavilyKey).focused($focus,equals:.tavily).textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("My Tavily account is free-only, no billing",isOn:$tavilyConfirmed)
                Toggle("Allow private protected storage if needed",isOn:$tavilyFallback)
                Button("Save free search key"){focus=nil;if model.saveWebKey(tavilyKey,confirmed:tavilyConfirmed,allowFallback:tavilyFallback){tavilyKey=""}}.disabled(!tavilyConfirmed||tavilyKey.isEmpty||model.busy)
                Text(WebSearchKey.fetch().isEmpty ? "Using keyless web search":"Search key stored").font(.caption).id(model.webKeyRevision)
                Button("Forget search key",role:.destructive){model.forgetWebKey()}.disabled(model.busy)
                Text("Local fair-use limit: 20 web requests/day, up to 600/month; provider limits may be lower. No paywall, private-site or sign-in bypass.").font(.caption)
            }
            Section("Connect free AI"){
                Text("Choose your provider, paste its full API key, confirm free-only use and connect. If a key is already stored, leave the box empty to test it.").font(.subheadline)
                Picker("Provider",selection:$provider){ForEach(Brain.allCases){b in Text(b.rawValue).tag(b)}}.disabled(model.setupBusy)
                Link("Create a free "+(provider == .router ? "OpenRouter":"Groq")+" key",destination:URL(string:provider == .router ? "https://openrouter.ai/keys":"https://console.groq.com/keys")!)
                SecureField(provider == .router ? "Paste full sk-or- API key":"Paste full gsk_ API key",text:$key).focused($focus,equals:.key).submitLabel(.done).onSubmit{focus=nil}.textInputAutocapitalization(.never).autocorrectionDisabled()
                PasteButton(payloadType:String.self){strings in if let value=strings.first{key=value;focus=nil}}.disabled(model.setupBusy)
                Text(model.connectionHint(provider)).font(.caption).foregroundStyle(.secondary).id(model.keyRevision)
                Toggle("Allow protected app storage if Keychain fails",isOn:$allowFallback)
                Text("Optional for sideloaded builds. Uses the app's iOS file protection, excluded from backup; never exported. Keychain is preferred.").font(.caption).foregroundStyle(.secondary)
                Toggle("I confirm this is a free-only account and allow cloud chat",isOn:$confirmed).disabled(model.setupBusy)
                Text("Use a $0 OpenRouter key cap and no billing/auto top-up. Connecting tests one free reply. Future cloud chats send the question and recent chat context to the enabled provider(s); memory optional.").font(.caption)
                Button{
                    focus=nil
                    if model.connect(provider,key:key,consented:confirmed,allowFallback:allowFallback){key=""}
                }label:{Label(model.setupBusy ? "Testing…" : "Connect and test free AI",systemImage:model.setupBusy ? "hourglass":"checkmark.circle").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(!confirmed||model.setupBusy||model.busy)
                if !model.setupResult.isEmpty{Text(model.setupResult).font(.callout).foregroundStyle(.cyan).textSelection(.enabled)}
                if model.setupBusy{ProgressView()}
                if model.available(provider){Button("Go to Dot"){focus=nil;model.selectedTab=0}}
            }
            Section("Personal AI"){
                TextField("Assistant name",text:$model.name).focused($focus,equals:.name).submitLabel(.done).onSubmit{focus=nil}
                Picker("Preferred brain",selection:$model.preferred){ForEach(Brain.allCases){b in Text(b.rawValue).tag(b.rawValue)}}
                Toggle("Read answers aloud",isOn:$model.speak)
            }
            Section("Connection status & privacy"){
                ForEach(Brain.allCases){b in
                    VStack(alignment:.leading){Text(b.rawValue).font(.headline);Text(model.connectionHint(b)).font(.caption);Text("\(model.remaining(b)) local requests left today").font(.caption).foregroundStyle(.secondary)}
                }
                Toggle("Allow sending chat to configured cloud AIs",isOn:$model.cloudConsent).disabled(model.setupBusy)
                Toggle("Groq free-only account",isOn:$model.groqFree).disabled(model.setupBusy)
                Toggle("OpenRouter free-only account",isOn:$model.routerFree).disabled(model.setupBusy)
                Toggle("Include relevant local memories",isOn:$model.memoryContext)
                Text("No paid fallbacks, no automatic upgrades. Voice is local when supported. Chat and memory use protected app storage; API keys never appear in notebook exports.").font(.caption)
                Button("Forget Groq key",role:.destructive){model.forget(.groq)}.disabled(model.setupBusy)
                Button("Forget OpenRouter key",role:.destructive){model.forget(.router)}.disabled(model.setupBusy)
                Text("Thompson Dot 1.2.0 · Independent build").font(.caption).foregroundStyle(.secondary)
            }
        }.scrollDismissesKeyboard(.interactively).navigationTitle("Settings").toolbar{ToolbarItemGroup(placement:.keyboard){Spacer();Button("Done"){focus=nil}}}.onDisappear{focus=nil}
            .onChange(of:provider){_ in key="";confirmed=false;model.setupResult=""}
        }
    }
}
