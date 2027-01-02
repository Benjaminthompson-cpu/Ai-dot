import SwiftUI
import Contacts
import ContactsUI
import AVFoundation

struct VoiceSettingsData:Codable {
    var contacts:[VoiceContact]=[]
    var routines:[VoiceRoutine]=[]
    var youtubeKey=""
    var freeYouTubeConfirmed=false
    var quotaDay=""
    var searches=0
}
@MainActor final class VoiceStore:ObservableObject {
    @Published var data=VoiceSettingsData()
    @Published var failure=""
    private let url:URL
    init(){
        let dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("VoicePrivate",isDirectory:true)
        url=dir.appendingPathComponent("settings.json")
        if FileManager.default.fileExists(atPath:url.path){
            do{let bytes=try Data(contentsOf:url);guard bytes.count<180_000 else{throw VoiceProblem.problem("Private settings are too large.")};data=try JSONDecoder().decode(VoiceSettingsData.self,from:bytes)}
            catch{failure="Private settings could not be loaded. Saving is paused."}
        }
    }
    func change(_ mutate:(inout VoiceSettingsData)->Void)->Bool {
        guard failure.isEmpty else{return false}
        var next=data;mutate(&next)
        do{
            let bytes=try JSONEncoder().encode(next)
            guard bytes.count<180_000 else{throw VoiceProblem.problem("Local settings limit reached.")}
            var dir=url.deletingLastPathComponent();try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            var exclude=URLResourceValues();exclude.isExcludedFromBackup=true;try dir.setResourceValues(exclude)
            var file=url;try bytes.write(to:file,options:[.atomic,.completeFileProtection]);try file.setResourceValues(exclude)
            data=next;return true
        }catch{failure="Could not save protected settings. Existing data has not been changed in memory.";return false}
    }
    func reserveSearch()->Bool{
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(secondsFromGMT:0);f.dateFormat="yyyy-MM-dd"
        let today=f.string(from:Date())
        guard data.freeYouTubeConfirmed, !data.youtubeKey.isEmpty, data.quotaDay != today || data.searches<15 else{return false}
        return change{if $0.quotaDay != today{$0.quotaDay=today;$0.searches=0};$0.searches+=1}
    }
}
struct YouTubeVideo:Decodable {
    struct VideoID:Decodable { let videoId:String? }
    struct Snippet:Decodable { let title:String;let channelTitle:String;let publishedAt:String }
    let id:VideoID
    let snippet:Snippet
}
private struct YouTubeResponse:Decodable {let items:[YouTubeVideo]}
private final class RejectRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
}
enum YouTubeSearch {
    static func newest(_ query:SearchContext,key:String) async throws->[YouTubeVideo]{
        guard key.hasPrefix("AIza"),(25...150).contains(key.count),!key.contains(where:{$0.isWhitespace}) else{throw VoiceProblem.problem("Add a valid free-only YouTube Data API key in Settings.")}
        var parameters=[URLQueryItem(name:"part",value:"snippet"),URLQueryItem(name:"type",value:"video"),URLQueryItem(name:"order",value:"date"),URLQueryItem(name:"maxResults",value:"20"),URLQueryItem(name:"q",value:query.query)]
        if let days=query.days{parameters.append(URLQueryItem(name:"publishedAfter",value:ISO8601DateFormatter().string(from:Date().addingTimeInterval(-Double(days)*86400))))}
        guard let url=VoiceCore.encodedURL(scheme:"https",host:"youtube.googleapis.com",path:"/youtube/v3/search",query:parameters) else{throw VoiceProblem.problem("Invalid query.")}
        var request=URLRequest(url:url);request.setValue(key,forHTTPHeaderField:"X-Goog-Api-Key")
        let config=URLSessionConfiguration.ephemeral;config.timeoutIntervalForRequest=20;config.timeoutIntervalForResource=30
        let session=URLSession(configuration:config,delegate:RejectRedirect(),delegateQueue:nil)
        defer{session.invalidateAndCancel()}
        let(data,response)=try await session.data(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,data.count<=1_000_000 else{throw VoiceProblem.problem("YouTube API unavailable or quota exceeded. No retry; use the free website search.")}
        let list=try JSONDecoder().decode(YouTubeResponse.self,from:data)
        return Array(list.items.filter{ item in guard let id=item.id.videoId else{return false};return id.range(of:"^[a-zA-Z0-9_-]{11}$",options:.regularExpression) != nil }.prefix(20)).sorted{$0.snippet.publishedAt>$1.snippet.publishedAt}
    }
}
struct PhonePicker:UIViewControllerRepresentable {
    let receive:(String,String)->Void
    func makeCoordinator()->Coordinator{Coordinator(receive)}
    func makeUIViewController(context:Context)->CNContactPickerViewController{
        let controller=CNContactPickerViewController();controller.delegate=context.coordinator
        controller.displayedPropertyKeys=[CNContactPhoneNumbersKey]
        controller.predicateForEnablingContact=NSPredicate(format:"phoneNumbers.@count > 0")
        controller.predicateForSelectionOfContact=NSPredicate(value:false)
        controller.predicateForSelectionOfProperty=NSPredicate(format:"key == 'phoneNumbers'")
        return controller
    }
    func updateUIViewController(_ uiViewController:CNContactPickerViewController,context:Context){}
    final class Coordinator:NSObject,CNContactPickerDelegate {
        let receive:(String,String)->Void
        init(_ action:@escaping (String,String)->Void){receive=action}
        func contactPicker(_ picker:CNContactPickerViewController,didSelect contactProperty:CNContactProperty){
            guard let number=contactProperty.value as? CNPhoneNumber else{return}
            let name=CNContactFormatter.string(from:contactProperty.contact,style:.fullName) ?? ""
            receive(name,number.stringValue)
        }
        func contactPicker(_ picker:CNContactPickerViewController,didSelect contact:CNContact){
            if contact.phoneNumbers.count==1{receive(CNContactFormatter.string(from:contact,style:.fullName) ?? "",contact.phoneNumbers[0].value.stringValue)}
        }
    }
}
@MainActor final class DialogueSpeaker:NSObject,ObservableObject,AVSpeechSynthesizerDelegate {
    private let synth=AVSpeechSynthesizer()
    private var utterance:AVSpeechUtterance?
    private var completion:(()->Void)?
    override init(){super.init();synth.delegate=self}
    func speak(_ words:String,then:(()->Void)?=nil){
        stop()
        let u=AVSpeechUtterance(string:words);u.voice=AVSpeechSynthesisVoice(language:"en-GB");u.rate=0.49
        utterance=u;completion=then;synth.speak(u)
    }
    func stop(){completion=nil;utterance=nil;synth.stopSpeaking(at:.immediate)}
    nonisolated func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didFinish utterance:AVSpeechUtterance){
        DispatchQueue.main.async { [weak self] in
            guard let self,self.utterance===utterance else{return}
            let action=self.completion;self.utterance=nil;self.completion=nil;action?()
        }
    }
}
@main @MainActor struct ThompsonVoiceApp:App {
    var body:some Scene{WindowGroup{VoiceHome().preferredColorScheme(.dark)}}
}
@MainActor struct VoiceHome:View {
    @StateObject private var store=VoiceStore()
    @StateObject private var voice=VoiceInput()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @FocusState private var inputFocus:Bool
    @AppStorage("voice.autoForeground") private var autoForeground=false
    @State private var tab=0
    @State private var command=""
    @State private var status="Ready for a complete sentence."
    @State private var plan:VoiceAction?
    @State private var context:SearchContext?
    @State private var voiceModeApproval=false
    @AppStorage("voice.conversationSpoken") private var spokenFeedback=true
    @AppStorage("voice.dialogue") private var handsFreeDialogue=true
    @AppStorage("voice.autoSearch") private var autoSearch=false
    @StateObject private var speaker=DialogueSpeaker()
    @State private var conversation:[VoiceTurn]=[]
    @State private var thinking=false
    @State private var thinkingTask:Task<Void,Never>?
    @State private var generation=UUID()
    @State private var dialogueDeadline=Date.distantPast
    @State private var followupBudget=0
    @State private var results:[YouTubeVideo]=[]
    @State private var busy=false
    @State private var searchTask:Task<Void,Never>?
    @State private var alias=""
    @State private var number=""
    @State private var contactPicker=false
    @State private var routinePhrase=""
    @State private var shortcutName=""
    @State private var apiKey=""
    @State private var freeConfirmed=false
    @State private var deleteContact:VoiceContact?
    @State private var deleteRoutine:VoiceRoutine?
    private let bg=Color(red:0.025,green:0.047,blue:0.09)
    private let aqua=Color(red:0.21,green:0.86,blue:0.94)
    var body:some View{
        TabView(selection:$tab){
            NavigationStack{home.navigationTitle("Thompson Voice").navigationBarTitleDisplayMode(.inline)}.tabItem{Label("Voice",systemImage:"waveform.circle.fill")}.tag(0)
            NavigationStack{people.navigationTitle("People").navigationBarTitleDisplayMode(.inline)}.tabItem{Label("People",systemImage:"person.crop.circle.badge.checkmark")}.tag(1)
            NavigationStack{routines.navigationTitle("Routines").navigationBarTitleDisplayMode(.inline)}.tabItem{Label("Routines",systemImage:"bolt.horizontal.circle")}.tag(2)
            NavigationStack{settings.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)}.tabItem{Label("Settings",systemImage:"gearshape.fill")}.tag(3)
        }.tint(aqua)
        .onChange(of:voice.finished){value in
            guard !value.isEmpty else{return}
            voiceModeApproval=false
            if plan != nil && VoiceConversation.approval(value){execute()}
            else if VoiceConversation.cancellation(value){cancelDialogue()}
            else{command=value;interpret()}
        }
        .onChange(of:voice.error){value in if !value.isEmpty{status=value;voiceModeApproval=false}}
        .onChange(of:scenePhase){phase in
            if phase != .active{voice.stop();speaker.stop();voiceModeApproval=false;followupBudget=0;if phase == .background{searchTask?.cancel();cancelThinking()}}
            else if autoForeground && tab==0 && plan==nil && !busy && !thinking {startAfterActivation()}
        }
        .onAppear{if autoForeground{startAfterActivation()}}
        .onChange(of:tab){_ in voice.stop();speaker.stop();voiceModeApproval=false;followupBudget=0;cancelThinking()}
        .onReceive(NotificationCenter.default.publisher(for:ProcessInfo.thermalStateDidChangeNotification)){_ in
            if ProcessInfo.processInfo.thermalState != .nominal{voice.stop();speaker.stop();searchTask?.cancel();cancelThinking();followupBudget=0;status="Paused until your iPhone cools."}
        }
    }
    private func startAfterActivation(){
        DispatchQueue.main.asyncAfter(deadline:.now()+0.7){
            guard autoForeground,scenePhase == .active,tab==0,plan==nil,!voice.active,!busy,!thinking else{return}
            listen()
        }
    }
    private func card<Content:View>(_ title:String,icon:String,@ViewBuilder content:()->Content)->some View{
        VStack(alignment:.leading,spacing:12){Label(title,systemImage:icon).font(.headline).foregroundStyle(aqua);content()}
            .padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(LinearGradient(colors:[Color.white.opacity(0.09),Color.white.opacity(0.035)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:22))
            .overlay(RoundedRectangle(cornerRadius:22).strokeBorder(Color.white.opacity(0.12)))
    }
    private func page<Content:View>(@ViewBuilder content:()->Content)->some View{
        ScrollView{VStack(alignment:.leading,spacing:16){content()}.padding(16).padding(.bottom,25)}
            .scrollDismissesKeyboard(.interactively)
            .background(ZStack{bg;RadialGradient(colors:[aqua.opacity(0.14),.clear],center:.topTrailing,startRadius:0,endRadius:420)}.ignoresSafeArea())
    }
    private var home:some View{
        page{
            VStack(spacing:16){
                ZStack{
                    Circle().stroke(aqua.opacity(0.16),lineWidth:2).frame(width:146,height:146)
                    Circle().stroke(aqua.opacity(voice.active ? 0.85:0.32),lineWidth:2).frame(width:122,height:122)
                    Circle().fill(LinearGradient(colors:[.cyan,.blue,.indigo,.black],startPoint:.topLeading,endPoint:.bottomTrailing)).frame(width:99,height:99).shadow(color:aqua.opacity(0.45),radius:20)
                    Image(systemName:voice.active ? "waveform":"mic.fill").font(.system(size:38,weight:.semibold)).foregroundStyle(.white)
                }.accessibilityHidden(true)
                Text(voice.active ? "Listening…":thinking ? "Understanding…":"Speak naturally").font(.system(.title2,design:.rounded).bold())
                Text(VoiceLocalAI.ready ? "On-device conversational AI · ready":"Apple Intelligence not ready · basic mode").font(.subheadline).foregroundStyle(.secondary)
                Button{if voice.active{voice.finish()}else{listen()}}label:{Label(voice.active ? "Stop and review":"Listen",systemImage:voice.active ? "stop.circle.fill":"mic.circle.fill").font(.headline).frame(maxWidth:.infinity).padding(.vertical,8)}.buttonStyle(.borderedProminent).disabled(busy||thinking)
                if voice.active{Button("Cancel listening"){voice.stop();speaker.stop();voiceModeApproval=false;followupBudget=0;status="Listening cancelled."}.buttonStyle(.bordered).tint(.secondary)}
                if voice.active && !voice.partial.isEmpty{Text(voice.partial).font(.callout).foregroundStyle(.white)}
            }.frame(maxWidth:.infinity).padding(18).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:26))
            card("Command",icon:"text.bubble"){
                TextField("Speak or type your request",text:$command,axis:.vertical).textFieldStyle(.roundedBorder).focused($inputFocus).lineLimit(2...5).disabled(voice.active)
                Button("Talk to Voice"){dialogueDeadline=Date().addingTimeInterval(75);followupBudget=2;interpret()}.buttonStyle(.borderedProminent).disabled(command.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty||voice.active||busy||thinking)
                if thinking{ProgressView("Thinking on your iPhone…");Button("Stop thinking"){cancelThinking();status="Stopped."}}
                Text(status).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                if !store.failure.isEmpty{Text(store.failure).font(.caption).foregroundStyle(.orange)}
            }
            if !conversation.isEmpty{card("Conversation",icon:"bubble.left.and.bubble.right.fill"){
                ForEach(Array(conversation.suffix(6).enumerated()),id:\.offset){_,turn in
                    VStack(alignment:.leading,spacing:4){Text(turn.role=="user" ? "YOU":"VOICE").font(.caption2.bold()).foregroundStyle(aqua);Text(turn.text).font(.callout)}
                        .padding(10).frame(maxWidth:.infinity,alignment:.leading).background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
                }
                Button("Clear conversation"){cancelDialogue();conversation=[];context=nil;results=[];command="";status="Conversation cleared."}.buttonStyle(.bordered)
            }}
            if let plan{review(plan)}
            if busy{ProgressView("Searching public YouTube metadata…");Button("Cancel search"){searchTask?.cancel();busy=false}.buttonStyle(.bordered)}
            if !results.isEmpty{card("Latest YouTube results",icon:"play.rectangle.fill"){
                Text("Newest first among returned public API results. Select a video to open YouTube.").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(results.enumerated()),id:\.offset){_,video in
                    if let id=video.id.videoId,let url=URL(string:"https://www.youtube.com/watch?v="+id){
                        Link(destination:url){VStack(alignment:.leading,spacing:4){Text(video.snippet.title).font(.headline);Text(video.snippet.channelTitle+" · "+String(video.snippet.publishedAt.prefix(10))).font(.caption).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading)};Divider()
                    }
                }
            }}
            if let context{card("Search context",icon:"arrow.trianglehead.clockwise"){
                Text(context.query).font(.headline);Text("Say “now refine search to newest videos” after returning to Voice.").font(.caption).foregroundStyle(.secondary)
                Button("Clear search context"){self.context=nil;results=[];status="Search context cleared."}
            }}
            card("Talk in your own words",icon:"sparkles"){
                ForEach(["Could you let Alex know I’m running late?","I fancy watching coding tutorials on YouTube","Actually, find me something much newer","Can you turn the torch on?"],id:\.self){example in Button{command=example;dialogueDeadline=Date().addingTimeInterval(75);followupBudget=2;interpret()}label:{HStack{Text(example).multilineTextAlignment(.leading);Spacer();Image(systemName:"arrow.up.left")}}.buttonStyle(.bordered)}
            }
            Text("Speech stays on-device. Other apps open using supported links or your approved Shortcuts; this app cannot operate their screens or silently send messages.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func listen(){
        guard !thinking,!busy else{return}
        speaker.stop();voiceModeApproval=false;status="Talk naturally. Ask or correct me in your own words.";inputFocus=false
        dialogueDeadline=Date().addingTimeInterval(75);followupBudget=2
        voice.start()
    }
    private func cancelThinking(){
        generation=UUID();thinkingTask?.cancel();thinkingTask=nil;thinking=false
    }
    private func cancelDialogue(){
        cancelThinking();voice.stop();speaker.stop();followupBudget=0;voiceModeApproval=false;plan=nil;status="Cancelled. Nothing else opened."
    }
    private func addTurn(_ role:String,_ words:String){
        conversation.append(VoiceTurn(role:role,text:String(words.prefix(1000))))
        conversation=Array(conversation.suffix(8))
    }
    private func say(_ words:String,follow:Bool=false){
        guard spokenFeedback else{return}
        speaker.speak(words,then:follow ? {
            guard handsFreeDialogue,scenePhase == .active,tab==0,!voice.active,!thinking,!busy,followupBudget>0,Date()<dialogueDeadline,ProcessInfo.processInfo.thermalState == .nominal else{return}
            followupBudget-=1
            voice.start()
        }:nil)
    }
    private func interpret(){
        inputFocus=false;guard !thinking,!busy else{return}
        if plan != nil && VoiceConversation.approval(command){execute();return}
        if VoiceConversation.cancellation(command){cancelDialogue();return}
        let utterance=VoiceCore.trim(command);guard !utterance.isEmpty else{return}
        speaker.stop();results=[]
        let previous=plan
        let earlier=conversation
        let previousSearch:SearchContext?
        if case .youtube(let search)?=previous{previousSearch=search}else{previousSearch=context}
        plan=nil
        addTurn("user",utterance)
        let ticket=UUID();generation=ticket;thinking=true
        status=VoiceLocalAI.ready ? "Understanding what you mean with Apple Intelligence…":"Apple Intelligence unavailable; trying basic understanding."
        thinkingTask=Task{
            defer{if generation==ticket{thinking=false;thinkingTask=nil}}
            let decision:ConversationDecision
            var usedAI=false
            do {
                if VoiceLocalAI.ready{
                    decision=try await VoiceLocalAI.understand(utterance,history:earlier,contacts:store.data.contacts,routines:store.data.routines,youtube:previousSearch,pending:previous);usedAI=true
                }else{
                    decision = .proposed(try VoiceCore.parse(utterance,contacts:store.data.contacts,routines:store.data.routines,context:previousSearch))
                }
                try Task.checkCancellation()
                guard generation==ticket,scenePhase == .active else{return}
                thinking=false
                switch decision{
                case .reply(let reply,let ask):
                    addTurn("assistant",reply);status=reply;say(reply,follow:ask)
                case .proposed(let action):
                    plan=action;let proposal=VoiceConversation.summary(action)
                    addTurn("assistant",proposal)
                    status=(usedAI ? "Understood your request.":"Basic understanding (Apple Intelligence is not ready).")+" Review or speak a correction."
                    if autoSearch {
                        switch action{case .youtube,.webSearch:execute();return;default:break}
                    }
                    say(proposal+". Shall I open it? You can say yes or tell me what to change.",follow:true)
                }
            }catch{
                guard generation==ticket,!Task.isCancelled else{return}
                thinking=false
                let reply=VoiceLocalAI.ready ? "I couldn't safely interpret that. Could you rephrase it?":error.localizedDescription
                addTurn("assistant",reply);status=reply;say(reply,follow:true)
            }
        }
    }
    private func review(_ action:VoiceAction)->some View{
        card("Review before opening",icon:"checkmark.shield"){
            switch action{
            case .message(let contact,let text):
                LabeledContent("App",value:"WhatsApp");LabeledContent("To",value:contact.alias);Text("+"+contact.phone).font(.caption).foregroundStyle(.secondary)
                Text(text).font(.title3.weight(.semibold)).frame(maxWidth:.infinity,alignment:.leading)
                Text("Opens the chat with your exact draft. Nothing is sent by Thompson Voice; use WhatsApp’s own Send button or Apple Voice Control.").font(.caption).foregroundStyle(.secondary)
            case .youtube(let search):
                LabeledContent("App",value:"YouTube");Text(search.query).font(.title3.bold())
                if let days=search.days{Text("Recent: last \(days) days on the website is best-effort. A free YouTube Data API key enables actual date-sorted results in this app.").font(.caption).foregroundStyle(.secondary)}
            case .routine(let routine,let input):
                LabeledContent("Run Shortcut",value:routine.shortcut)
                if !input.isEmpty{Text(input).font(.callout)}
                Text("This hands control to the Shortcut you created. Confirm only if you know what it does and it cannot incur costs.").font(.caption).foregroundStyle(.orange)
            case .webSearch(let query):
                LabeledContent("Search",value:"Google");Text(query)
            }
            Button{execute()}label:{Label(actionTitle(action),systemImage:"arrow.right.circle.fill").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(voice.active||busy)
            Button{voiceModeApproval=true;status="Tell me if this is right, or tell me what to change.";speaker.stop();dialogueDeadline=Date().addingTimeInterval(75);followupBudget=2;voice.start()}label:{Label("Reply by voice",systemImage:"mic.badge.checkmark")}.buttonStyle(.bordered).disabled(voice.active||busy)
            Button("Cancel action",role:.cancel){cancelDialogue()}.buttonStyle(.bordered)
        }
    }
    private func actionTitle(_ action:VoiceAction)->String{
        switch action{case .message:return "Open WhatsApp draft";case .youtube:return "Open YouTube search";case .routine:return "Run Shortcut";case .webSearch:return "Open web search"}
    }
    private func execute(){
        guard let action=plan,scenePhase == .active,!busy else{return}
        voice.stop();speaker.stop();followupBudget=0;voiceModeApproval=false;plan=nil;addTurn("assistant","Approved handoff: "+VoiceConversation.summary(action))
        switch action{
        case .message(let contact,let text):
            guard let url=VoiceCore.whatsapp(contact,text) else{status="Invalid message or contact.";return}
            openURL(url){accepted in status=accepted ? "Handed draft to WhatsApp or its website. Sending not verified.":"Could not open WhatsApp."}
        case .youtube(let search):
            context=search
            if search.days != nil && store.data.freeYouTubeConfirmed && !store.data.youtubeKey.isEmpty{
                guard store.reserveSearch() else{status="Free daily search limit reached. Disconnect the optional API key to use the website.";return}
                busy=true;results=[]
                let key=store.data.youtubeKey
                searchTask=Task{
                    defer{busy=false;searchTask=nil}
                    do{let videos=try await YouTubeSearch.newest(search,key:key);try Task.checkCancellation();results=videos;status="Verified \(videos.count) public results, newest-first among those returned."}
                    catch{status=Task.isCancelled ? "Search cancelled.":"Could not fetch YouTube results. Check the free key or quota. No automatic retry."}
                }
            }else if let url=VoiceCore.youtube(search){
                openURL(url){accepted in status=accepted ? (search.days == nil ? "Opened search. Return here for refinements.":"Opened a date-limited search; YouTube decides the ranking."):"Could not open YouTube."}
            }
        case .routine(let routine,let input):
            guard let url=VoiceCore.shortcut(routine,input:input) else{status="Invalid Shortcut name.";return}
            openURL(url){accepted in status=accepted ? "Opened Shortcuts. Its completion is not verified.":"Could not open the configured Shortcut."}
        case .webSearch(let query):
            if let url=VoiceCore.web(query){openURL(url){accepted in status=accepted ? "Opened web search.":"Could not open web search."}}
        }
    }
    private var people:some View{
        page{
            card("Teach me a contact",icon:"person.badge.plus"){
                Text("Add a short spoken alias and one WhatsApp number. Choose only that person’s number; contacts never leave the app until you approve a draft.").font(.caption).foregroundStyle(.secondary)
                Button("Choose a phone contact"){contactPicker=true}.buttonStyle(.borderedProminent)
                TextField("Spoken alias",text:$alias).textFieldStyle(.roundedBorder)
                TextField("Phone, e.g. +44…",text:$number).keyboardType(.phonePad).textFieldStyle(.roundedBorder)
                Button("Save alias"){
                    guard VoiceCore.cleanAlias(alias),let canonical=VoiceCore.phone(number) else{status="Enter a valid alias and international number.";return}
                    let name=VoiceCore.trim(alias)
                    if store.data.contacts.contains(where:{VoiceCore.normalize($0.alias)==VoiceCore.normalize(name)}){status="Alias already exists. Remove the old entry first.";return}
                    if store.data.contacts.count>=100{status="Contact limit reached.";return}
                    if store.change({$0.contacts.append(VoiceContact(alias:name,phone:canonical))}){alias="";number="";status="Contact saved on this iPhone."}
                }.buttonStyle(.bordered)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            card("Saved aliases",icon:"person.2.fill"){
                if store.data.contacts.isEmpty{Text("No contacts yet.").foregroundStyle(.secondary)}
                ForEach(store.data.contacts){contact in HStack{VStack(alignment:.leading){Text(contact.alias).font(.headline);Text("+"+contact.phone).font(.caption).foregroundStyle(.secondary)};Spacer();Button(role:.destructive){deleteContact=contact}label:{Image(systemName:"trash")}.accessibilityLabel("Remove "+contact.alias)};Divider()}
            }
        }
        .sheet(isPresented:$contactPicker){PhonePicker{selectedName,phone in alias=selectedName;number=phone;contactPicker=false}}
        .alert("Remove contact?",isPresented:Binding(get:{deleteContact != nil},set:{if !$0{deleteContact=nil}})){
            Button("Remove",role:.destructive){if let c=deleteContact{_ = store.change{$0.contacts.removeAll{$0.id==c.id}}};deleteContact=nil}
            Button("Cancel",role:.cancel){deleteContact=nil}
        }message:{Text("Only the local voice alias is removed. Your iPhone contact is unchanged.")}
    }
    private var routines:some View{
        page{
            card("Build your own commands",icon:"bolt.badge.clock"){
                Text("Create an ordinary iPhone Shortcut with the system or app actions you want, then save its exact name and a spoken phrase here. For example, a Shortcut that opens Camera, turns on the torch or adjusts brightness.").font(.caption).foregroundStyle(.secondary)
                Button("Open Shortcuts app"){if let url=URL(string:"shortcuts://"){openURL(url)}}.buttonStyle(.borderedProminent)
                TextField("Spoken phrase (e.g. open camera)",text:$routinePhrase).textFieldStyle(.roundedBorder)
                TextField("Exact saved Shortcut name",text:$shortcutName).textFieldStyle(.roundedBorder)
                Button("Save routine"){
                    let phrase=VoiceCore.trim(routinePhrase),name=VoiceCore.trim(shortcutName)
                    guard VoiceCore.cleanAlias(phrase),VoiceCore.cleanAlias(name),store.data.routines.count<100,!store.data.routines.contains(where:{VoiceCore.normalize($0.phrase)==VoiceCore.normalize(phrase)}) else{status="Enter a unique phrase and exact Shortcut name.";return}
                    if store.change({$0.routines.append(VoiceRoutine(phrase:phrase,shortcut:name))}){routinePhrase="";shortcutName="";status="Routine saved. Say the phrase, or add “with” followed by its text input."}
                }.buttonStyle(.bordered)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            card("Saved routines",icon:"list.bullet.rectangle"){
                if store.data.routines.isEmpty{Text("No custom routines yet.").foregroundStyle(.secondary)}
                ForEach(store.data.routines){routine in HStack{VStack(alignment:.leading){Text(routine.phrase).font(.headline);Text(routine.shortcut).font(.caption).foregroundStyle(.secondary)};Spacer();Button(role:.destructive){deleteRoutine=routine}label:{Image(systemName:"trash")}};Divider()}
            }
        }.alert("Remove local routine?",isPresented:Binding(get:{deleteRoutine != nil},set:{if !$0{deleteRoutine=nil}})){
            Button("Remove",role:.destructive){if let r=deleteRoutine{_ = store.change{$0.routines.removeAll{$0.id==r.id}}};deleteRoutine=nil}
            Button("Cancel",role:.cancel){deleteRoutine=nil}
        }message:{Text("The Shortcut itself is not deleted.")}
    }
    private var settings:some View{
        page{
            card("Hands-free activation",icon:"waveform.badge.mic"){
                Toggle("Listen when Voice comes to foreground",isOn:$autoForeground)
                Toggle("Spoken conversational replies",isOn:$spokenFeedback)
                Toggle("Listen again after a reply",isOn:$handsFreeDialogue)
                Toggle("Open search requests automatically",isOn:$autoSearch)
                Text("Up to two automatic follow-ups after you start a session; no background mic. Messages and routines always need your explicit approval.").font(.caption).foregroundStyle(.secondary)
                LabeledContent("Language understanding",value:VoiceLocalAI.ready ? "Apple Intelligence ready":"Basic fallback · enable Apple Intelligence")
                Text("Free Apple Intelligence interprets the meaning of your words and remembers the recent conversation on this device. No AI key is required.").font(.caption).foregroundStyle(.secondary)
                Text("Optional foreground microphone sessions last up to 20 seconds. To activate with “Hey Dot” from another app, open iPhone Settings → Accessibility → Vocal Shortcuts, then choose Siri Request and enter “Open Thompson Voice”. Enable foreground listening here. This is a system-assisted wake phrase, not always-on app listening.").font(.caption).foregroundStyle(.secondary)
                Link("Apple Vocal Shortcuts guide",destination:URL(string:"https://support.apple.com/en-gb/guide/iphone/iph7f242ea2c/ios")!)
                Link("Apple system Voice Control guide",destination:URL(string:"https://support.apple.com/en-gb/guide/iphone/iph2c21a3c88/27/ios/27")!)
            }
            card("Newest-first YouTube (optional)",icon:"calendar.badge.clock"){
                Text("No key needed for normal YouTube handoffs or date-limited searches. For true date-ordered public results, use an API key from a free-only Google project with no billing. Results open in YouTube; no account access, uploads or downloads.").font(.caption).foregroundStyle(.secondary)
                SecureField("Optional YouTube Data API key",text:$apiKey).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("I confirm this is free-only, no billing",isOn:$freeConfirmed)
                Button("Save free key"){
                    let key=VoiceCore.trim(apiKey)
                    guard freeConfirmed,key.hasPrefix("AIza"),(25...150).contains(key.count),!key.contains(where:{$0.isWhitespace}) else{status="Confirm a free key and enter its full value.";return}
                    if store.change({$0.youtubeKey=key;$0.freeYouTubeConfirmed=true}){apiKey="";status="Key saved in protected local storage."}
                }.buttonStyle(.bordered).disabled(!freeConfirmed)
                if !store.data.youtubeKey.isEmpty{Button("Remove API key",role:.destructive){_ = store.change{$0.youtubeKey="";$0.freeYouTubeConfirmed=false};apiKey="";freeConfirmed=false;status="Using keyless website search."}}
                Text(store.data.youtubeKey.isEmpty ? "Website search only":"Free-key mode · maximum 15 API searches daily").font(.caption).foregroundStyle(.secondary)
                Link("Official Google API setup",destination:URL(string:"https://developers.google.com/youtube/data/getting-started")!)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            card("Privacy and limits",icon:"lock.shield"){
                Text("No transcript history, background recording, arbitrary screen injection, automatic messaging or purchase actions. People and routines remain in protected app storage. External links and Shortcuts only open after your review.").font(.caption).foregroundStyle(.secondary)
                Text("Thompson Voice 1.1.0 · £0 build").font(.caption.bold())
            }
        }
    }
}
