import SwiftUI
import FoundationModels
import Security
import PhotosUI
import Vision
import Speech
import AVFoundation
import UserNotifications
import WebKit

@main
struct DotApp: App {
    var body: some Scene { WindowGroup {
            TabView {
                ChatView().tabItem { Label("Dot", systemImage: "circle.fill") }
                TodoView().tabItem { Label("To-dos", systemImage: "checklist") }
                Web(address: "https://chatgpt.com").tabItem { Label("ChatGPT", systemImage: "bubble.left") }
                Web(address: "https://chatgpt.com/dots", desktop: true).tabItem { Label("My ChatGPT Dot", systemImage: "circle.circle") }
                Web(address: "https://claude.ai").tabItem { Label("Claude", systemImage: "sparkle") }
            }
            .modifier(FaceLock())
            .modifier(ThemeStyle())
        } }
}

struct Msg: Identifiable, Codable {
    var id = UUID()
    let mine: Bool
    let text: String
    var source: String? = nil
}

enum Keys {
    static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: name]
    }
    static func save(_ name: String, _ value: String) {
        SecItemDelete(query(name) as CFDictionary)
        var q = query(name)
        q[kSecValueData as String] = Data(value.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        SecItemAdd(q as CFDictionary, nil)
    }
    static func load(_ name: String) -> String {
        var q = query(name)
        q[kSecReturnData as String] = true
        var out: AnyObject?
        SecItemCopyMatching(q as CFDictionary, &out)
        return (out as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

struct Failure: LocalizedError {
    let errorDescription: String?
}

enum AI {
    static func online(url: String, key: String, model: String, system: String, history: [Msg]) async throws -> String {
        var messages = [["role": "system", "content": system]]
        messages += history.suffix(12).map { ["role": $0.mine ? "user" : "assistant", "content": $0.text] }
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "messages": messages])
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let choice = (json?["choices"] as? [[String: Any]])?.first
        guard code == 200, let text = (choice?["message"] as? [String: Any])?["content"] as? String else {
            throw Failure(errorDescription: "Error \(code)")
        }
        return text
    }

    static func onDevice(system: String, history: [Msg]) async throws -> String {
        guard case .available = SystemLanguageModel.default.availability else {
            throw Failure(errorDescription: "Turn on Apple Intelligence in Settings")
        }
        let talk = history.suffix(6).map { ($0.mine ? "User: " : "Dot: ") + $0.text }.joined(separator: "\n")
        let session = LanguageModelSession(instructions: system)
        return try await session.respond(to: talk).content
    }
}

struct ChatView: View {
    @State private var messages: [Msg] = []
    @State private var input = ""
    @State private var busy = false
    @State private var showSettings = false
    @FocusState private var typing: Bool
    @StateObject private var ear = Listener()
    @State private var handsFree = false
    @State private var showIdeas = false
    @State private var showLook = false
    @State private var showMemory = false
    @AppStorage("webSearch") private var webSearch = false
    @AppStorage("useCalendar") private var useCalendar = false
    @State private var showLive = false
    @AppStorage("parallel") private var parallel = false
    @AppStorage("faceLock") private var faceLock = false
    @AppStorage("welcomed") private var welcomed = false
    @State private var fresh: UUID?
    @State private var showChats = false
    @State private var showTranslator = false
    @AppStorage("dotName") private var dotName = "Dot"
    @AppStorage("listenNow") private var listenNow = false
    @State private var photo: PhotosPickerItem?
    @State private var photoText = ""
    @State private var voice = AVSpeechSynthesizer()
    @AppStorage("speak") private var speak = false
    @AppStorage("todos") private var todos = Data()
    @AppStorage("lastCatchUp") private var lastCatchUp = ""
    @AppStorage("engine") private var engine = "Auto"
    @AppStorage("notes") private var notes = ""
    @AppStorage("chat") private var saved = Data()
    @AppStorage("groqModel") private var groqModel = "openai/gpt-oss-20b"
    @AppStorage("routerModel") private var routerModel = "openrouter/free"

    private var chatList: some View {
                ScrollViewReader { proxy in
                    ScrollView {
                        if messages.isEmpty {
                            VStack(spacing: 6) {
                                Text("Hello").font(.largeTitle.weight(.semibold))
                                Text("What can I help with?").foregroundStyle(.secondary)
                            }
                            .padding(.top, 40)
                        }
                        ForEach(messages) { m in
                            VStack(alignment: m.mine ? .trailing : .leading) {
                                Bubble(message: m, typeOut: m.id == fresh)
                                if let s = m.source { Text(s).font(.caption2).foregroundStyle(.secondary) }
                            }
                            .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
                            .padding(.horizontal)
                            .id(m.id)
                        }
                    }
                    .scrollDismissesKeyboard(.immediately)
                    .onTapGesture { typing = false }
                    .onChange(of: messages.count) { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
                }
    }

    @ViewBuilder private var controls: some View {
        if ear.listening { Text(ear.partial.isEmpty ? "Listening…" : ear.partial).font(.footnote).foregroundStyle(.secondary) }
        if !ear.problem.isEmpty { Text(ear.problem).font(.footnote).foregroundStyle(.red) }
        if !photoText.isEmpty { Label("Photo added", systemImage: "photo").font(.footnote) }
        chips
        inputBar
    }

    private var chips: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("AI", selection: $engine) {
                    ForEach(["Auto", "Server", "Apple", "Groq", "OpenRouter"], id: \.self) { Text($0) }
                }
                Toggle("Ask all at once", isOn: $parallel)
            } label: {
                Label(parallel ? "All AIs" : engine, systemImage: "sparkles")
            }
            .buttonStyle(.glass)
            Toggle(isOn: $webSearch) { Label("Web", systemImage: "globe") }
                .toggleStyle(.button)
                .buttonStyle(.glass)
            Toggle(isOn: $handsFree) { Label("Hey \(dotName)", systemImage: "waveform") }
                .toggleStyle(.button)
                .buttonStyle(.glass)
                .onChange(of: handsFree) { if handsFree { speak = true } else { ear.stop() } }
        }
        .font(.footnote.weight(.medium))
        .lineLimit(1)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 12) {
            PhotosPicker(selection: $photo, matching: .images) { Image(systemName: "plus").font(.title3) }
                .padding(.bottom, 4)
            TextField("Ask \(dotName)", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .padding(.vertical, 5)
            Button { mainButton() } label: {
                Image(systemName: ear.listening ? "stop.circle.fill" : input.isEmpty ? "mic.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 32))
            }
            .disabled(busy || (handsFree && input.isEmpty))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    // One button: send when there is text, otherwise talk
    func mainButton() {
        if ear.listening {
            ear.finish()
        } else if input.isEmpty {
            voice.stopSpeaking(at: .immediate)
            speak = true
            ear.start()
        } else {
            send()
        }
    }

    private var screen: some View {
            GeometryReader { geo in
                let wide = geo.size.width > 600
                let layout = wide ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout())
                layout {
                DotFace(busy: busy, listening: ear.listening)
                    .scaleEffect(wide ? 1.6 : 1)
                    .frame(width: wide ? geo.size.width * 0.35 : nil)
                VStack {
                    chatList
                    controls
                }
                }
            }
            .background(Backdrop())
            .sensoryFeedback(.impact, trigger: messages.count)
            .sensoryFeedback(.start, trigger: ear.listening) { _, now in now }
            .onChange(of: messages.count) {
                if let last = messages.last, !last.mine { fresh = last.id; Chime.play() }
            }
            .fullScreenCover(isPresented: Binding(get: { !welcomed }, set: { welcomed = !$0 })) { WelcomeView() }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                Button("New chat", systemImage: "square.and.pencil") { messages = []; saved = Data() }.disabled(busy)
                Button("Settings", systemImage: "gearshape") { showSettings = true }
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Ideas") { showIdeas = true }
                    Button("Personalise") { showLook = true }
                    Button("Memory") { showMemory = true }
                    Toggle("Use my calendar", isOn: $useCalendar)
                    Button("Live conversation") { handsFree = false; ear.stop(); voice.stopSpeaking(at: .immediate); showLive = true }
                    Toggle("Face ID lock", isOn: $faceLock)
                    Button("Saved chats") { showChats = true }
                    Button("Translator") { handsFree = false; ear.stop(); showTranslator = true }
                    Button("Play a quiz") { play("Quiz me. Ask one general knowledge question at a time and mark my answer.") }
                    Button("Word game") { play("Let's play a word chain. Each word starts with the last letter of the previous one. You go first.") }
                }
                Button("Voice", systemImage: speak ? "speaker.wave.2.fill" : "speaker.slash") {
                    speak.toggle()
                    if !speak { voice.stopSpeaking(at: .immediate) }
                }
                }
            }
    }

    private var sheets: some View {
        screen
            .sheet(isPresented: $showIdeas) { IdeasView() }
            .sheet(isPresented: $showLook) { PersonaliseView() }
            .sheet(isPresented: $showMemory) { MemoryView() }
            .fullScreenCover(isPresented: $showLive) { LiveView() }
            .sheet(isPresented: $showChats) { ChatsView(messages: $messages) }
            .sheet(isPresented: $showTranslator) { TranslatorView() }
    }

    var body: some View {
        NavigationStack {
            sheets
            .onChange(of: photo) { readPhoto() }
            .onChange(of: ear.heard) { heardSomething() }
            .onDisappear { handsFree = false; ear.stop() }
            .task(id: listenNow) {
                if listenNow {
                    listenNow = false
                    speak = true
                    ear.start()
                }
            }
            .task {
                // In hands-free mode, start listening again once the dot is quiet
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(0.7))
                    if handsFree && !showLive && !showTranslator && !ear.listening && !busy && !voice.isSpeaking { ear.start() }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .onAppear { messages = (try? JSONDecoder().decode([Msg].self, from: saved)) ?? []; catchUp() }
        }
    }

    func openTodos() -> String {
        let list = (try? JSONDecoder().decode([Todo].self, from: todos)) ?? []
        return list.map { item in
            if let due = item.due { return "• \(item.title) (\(due.formatted(date: .abbreviated, time: .shortened)))" }
            return "• \(item.title)"
        }.joined(separator: "\n")
    }

    // Once a day, the dot lists what is still to do
    func catchUp() {
        let today = Date.now.formatted(date: .numeric, time: .omitted)
        guard today != lastCatchUp else { return }
        lastCatchUp = today
        Task {
            let all = [await Today.events(), openTodos()].filter { !$0.isEmpty }.joined(separator: "\n")
            guard !all.isEmpty else { return }
            messages.append(Msg(mine: false, text: "Here's your catch-up:\n" + all, source: "Dot"))
            saved = (try? JSONEncoder().encode(messages)) ?? Data()
        }
    }

    func heardSomething() {
        var words = ear.heard?.text ?? ""
        if handsFree {
            guard let wake = words.range(of: "hey " + dotName, options: .caseInsensitive) else { return }
            words = String(words[wake.upperBound...])
        }
        words = words.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
        guard !words.isEmpty, !busy else { return }
        input = words
        send()
    }

    func readPhoto() {
        guard let photo else { return }
        Task {
            if let data = try? await photo.loadTransferable(type: Data.self) {
                let request = VNRecognizeTextRequest()
                try? VNImageRequestHandler(data: data).perform([request])
                photoText = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                if photoText.isEmpty { messages.append(Msg(mine: false, text: "I couldn't find any words in that photo.", source: "Dot")) }
            }
            self.photo = nil
        }
    }

    // "Remind me to ..." and "add to-do ..." are saved without asking an AI
    func quickTodo(_ text: String) -> Bool {
        guard let start = ["remind me to ", "add to-do ", "add to do ", "add todo "]
            .compactMap({ text.range(of: $0, options: [.caseInsensitive, .anchored]) }).first else { return false }
        var title = String(text[start.upperBound...])
        var due: Date?
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        if let match = detector?.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let range = Range(match.range, in: title), let date = match.date {
            due = date > .now ? date : date.addingTimeInterval(86400)
            title.removeSubrange(range)
        }
        let item = Todo(title: title.trimmingCharacters(in: CharacterSet(charactersIn: " ,.")), due: due)
        let list = (try? JSONDecoder().decode([Todo].self, from: todos)) ?? []
        todos = (try? JSONEncoder().encode(list + [item])) ?? Data()
        Reminders.schedule(item)
        let when = due.map { " for " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
        let answer = "Added \(item.title)\(when)."
        messages.append(Msg(mine: false, text: answer, source: "Dot"))
        saved = (try? JSONEncoder().encode(messages)) ?? Data()
        if speak { voice.speak(Look.utterance(answer)) }
        return true
    }

    func play(_ request: String) {
        guard !busy else { return }
        input = request
        send()
    }

    func send() {
        messages.append(Msg(mine: true, text: input))
        input = ""
        typing = false
        let asked = messages.last?.text ?? ""
        if quickTodo(asked) { return }
        if let start = asked.range(of: "remember ", options: [.caseInsensitive, .anchored]) {
            Memory.add(String(asked[start.upperBound...]))
            messages.append(Msg(mine: false, text: "I'll remember that.", source: "Dot"))
            saved = (try? JSONEncoder().encode(messages)) ?? Data()
            return
        }
        busy = true
        let extra = photoText
        photoText = ""
        let history = messages
        let system = "You are \(dotName), a helpful assistant. About the user: \(notes)\nTheir to-do list:\n\(openTodos())"
        Task {
            let found = await Lookup.find(asked)
            var prompt = system
            prompt += "\nRemembered:\n" + Memory.all.suffix(30).joined(separator: "\n")
            if asked.localizedCaseInsensitiveContains("today") { prompt += "\nToday's calendar:\n" + (await Today.events()) }
            if !extra.isEmpty { prompt += "\nText from the user's photo:\n" + String(extra.prefix(3000)) }
            if let found { prompt += "\nUse this information from \(found.link):\n" + found.text }
            if parallel {
                let replies = await AI.askAll(system: prompt, history: history)
                messages.append(contentsOf: replies)
                if speak, let first = replies.first(where: { !($0.source ?? "").hasSuffix("(failed)") }) {
                    voice.speak(Look.utterance(first.text))
                }
                saved = (try? JSONEncoder().encode(messages)) ?? Data()
                busy = false
                return
            }
            var reply = Msg(mine: false, text: "No AI could answer. Check your keys and connection.")
            var errors: [String] = []
            for name in engine == "Auto" ? ["Server", "Groq", "OpenRouter", "Apple"] : [engine] {
                do {
                    let text = try await AI.ask(name, system: prompt, history: history)
                    reply = Msg(mine: false, text: text, source: found.map { name + " • " + $0.link } ?? name)
                    break
                } catch {
                    errors.append("\(name): \(error.localizedDescription)")
                }
            }
            if reply.source == nil { reply = Msg(mine: false, text: errors.joined(separator: "\n")) }
            messages.append(reply)
            if speak && reply.source != nil { voice.speak(Look.utterance(reply.text)) }
            saved = (try? JSONEncoder().encode(messages)) ?? Data()
            busy = false
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var groq = Keys.load("Groq")
    @State private var router = Keys.load("OpenRouter")
    @State private var server = Keys.load("Server")
    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("theme") private var theme = "Classic"
    @AppStorage("notes") private var notes = ""
    @AppStorage("groqModel") private var groqModel = "openai/gpt-oss-20b"
    @AppStorage("routerModel") private var routerModel = "openrouter/free"

    var body: some View {
        NavigationStack {
            Form {
                Section("Theme") {
                    Picker("Theme", selection: $theme) { ForEach(Theme.names, id: \.self) { Text($0) } }
                        .pickerStyle(.inline)
                        .labelsHidden()
                }
                Section("My Cloudflare server") {
                    TextField("https://…workers.dev", text: $serverURL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    SecureField("Server password", text: $server)
                }
                Section("Free API keys") {
                    SecureField("Groq key", text: $groq)
                    SecureField("OpenRouter key", text: $router)
                }
                Section("Models") {
                    TextField("Groq model", text: $groqModel)
                    TextField("OpenRouter model", text: $routerModel)
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                Section("What Dot should remember") {
                    TextField("About you", text: $notes, axis: .vertical)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                Button("Done") {
                    Keys.save("Server", server)
                    Keys.save("Groq", groq)
                    Keys.save("OpenRouter", router)
                    dismiss()
                }
            }
        }
    }
}

struct Web: UIViewRepresentable {
    let address: String
    var desktop = false
    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        if desktop { setup.defaultWebpagePreferences.preferredContentMode = .desktop }
        let view = WKWebView(frame: .zero, configuration: setup)
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: URL(string: address)!))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct DotFace: View {
    let busy: Bool
    var listening = false
    @AppStorage("celebrate") private var celebrate = 0.0
    @AppStorage("colour") private var colour = "Purple"
    @AppStorage("theme") private var theme = "Classic"
    @State private var poked = false

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let hour = Calendar.current.component(.hour, from: context.date)
            let happy = poked || context.date.timeIntervalSince1970 - celebrate < 8
            let sleepy = (hour >= 22 || hour < 7) && !busy && !listening && !happy
            let blink = t.truncatingRemainder(dividingBy: 3.5) < 0.15
            let bob = sin(t * (busy ? 8 : 2)) * (busy ? 6 : 4)
            let look = busy ? sin(t * 4) * 5 : sin(t * 0.7) * 2
            ZStack {
                Circle().fill(.linearGradient(colors: Theme.named(theme, colour: colour).orb, startPoint: .top, endPoint: .bottom))
                VStack(spacing: 8) {
                    HStack(spacing: 18) {
                        ForEach(0..<2, id: \.self) { _ in
                            Capsule().fill(.white).frame(width: 11, height: blink ? 3 : sleepy ? 6 : listening ? 22 : 17)
                        }
                    }
                    .offset(x: look)
                    if busy {
                        Ellipse().fill(.white).frame(width: 14, height: 5 + abs(sin(t * 10)) * 11)
                    } else {
                        Circle()
                            .trim(from: 0.05, to: 0.45)
                            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .frame(width: happy ? 40 : 28, height: happy ? 40 : 28)
                            .offset(y: -8)
                            .frame(height: 16)
                    }
                }
            }
            .frame(width: 90, height: 90)
            .scaleEffect(poked ? 1.2 : 1)
            .offset(y: bob)
        }
        .frame(height: 115)
        .onTapGesture {
            withAnimation(.bouncy) { poked = true }
            Task {
                try? await Task.sleep(for: .seconds(0.8))
                withAnimation(.bouncy) { poked = false }
            }
        }
    }
}

struct Todo: Identifiable, Codable {
    var id = UUID()
    let title: String
    var due: Date? = nil
}

struct TodoView: View {
    @AppStorage("todos") private var saved = Data()
    @State private var title = ""
    @State private var remind = false
    @State private var due = Date.now.addingTimeInterval(3600)

    var items: [Todo] { (try? JSONDecoder().decode([Todo].self, from: saved)) ?? [] }

    var body: some View {
        NavigationStack {
            List {
                Section("New to-do") {
                    TextField("What needs doing?", text: $title)
                    Toggle("Remind me", isOn: $remind)
                    if remind { DatePicker("When", selection: $due, in: Date.now...) }
                    Button("Add") { add() }.disabled(title.isEmpty)
                }
                Section("To do (swipe to finish)") {
                    ForEach(items) { item in
                        VStack(alignment: .leading) {
                            Text(item.title)
                            if let d = item.due { Text(d, format: .dateTime).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .onDelete { offsets in
                        var list = items
                        let ids = offsets.map { list[$0].id.uuidString }
                        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
                        list.remove(atOffsets: offsets)
                        saved = (try? JSONEncoder().encode(list)) ?? Data()
                        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "celebrate")
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            }
            .navigationTitle("To-dos")
            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
        }
    }

    func add() {
        let item = Todo(title: title, due: remind ? due : nil)
        saved = (try? JSONEncoder().encode(items + [item])) ?? Data()
        title = ""
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Reminders.schedule(item)
    }
}

struct Heard: Equatable {
    let id = UUID()
    let text: String
}

// Turns speech into text. A short pause ends the sentence.
final class Listener: ObservableObject {
    @Published var listening = false
    @Published var partial = ""
    @Published var heard: Heard?
    @Published var problem = ""

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-GB"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var pause: Timer?
    private var session = 0

    func start() {
        guard !listening else { return }
        listening = true
        session += 1
        let mine = session
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioApplication.requestRecordPermission { allowed in
                DispatchQueue.main.async {
                    guard mine == self.session else { return }
                    if status == .authorized && allowed { self.record(mine) } else {
                        self.problem = "Allow Microphone and Speech Recognition for Dot in Settings"
                        self.listening = false
                    }
                }
            }
        }
    }

    private func record(_ mine: Int) {
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            let request = SFSpeechAudioBufferRecognitionRequest()
            self.request = request
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
            problem = ""
            task = recognizer?.recognitionTask(with: request) { result, error in
                DispatchQueue.main.async {
                    guard mine == self.session else { return }
                    if let result {
                        self.partial = result.bestTranscription.formattedString
                        self.pause?.invalidate()
                        self.pause = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { _ in self.finish() }
                        if result.isFinal { self.finish() }
                    } else if error != nil {
                        self.finish()
                    }
                }
            }
            if task == nil { stop() }
        } catch {
            problem = "Microphone could not start"
            stop()
        }
    }

    func finish() {
        let text = partial
        stop()
        if !text.isEmpty { heard = Heard(text: text) }
    }

    func stop() {
        session += 1
        pause?.invalidate()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        partial = ""
        listening = false
    }
}

enum Reminders {
    static func schedule(_ item: Todo) {
        guard let date = item.due else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Dot reminder"
            content.body = item.title
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: trigger))
        }
    }
}

// "look up ..." searches Wikipedia. A pasted https link is read directly.
enum Lookup {
    static func find(_ text: String) async -> (text: String, link: String)? {
        if let word = text.split(whereSeparator: { $0.isWhitespace }).first(where: { $0.hasPrefix("https://") }),
           let url = URL(string: String(word)),
           let (data, _) = try? await URLSession.shared.data(from: url) {
            var page = String(decoding: data, as: UTF8.self)
            for pattern in ["(?s)<(script|style)[^>]*>.*?</(script|style)>", "<[^>]+>", "\\s+"] {
                page = page.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
            }
            return (String(page.prefix(4000)), url.absoluteString)
        }
        guard let start = text.range(of: "look up ", options: .caseInsensitive) else { return nil }
        var parts = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        parts.queryItems = ["action": "query", "format": "json", "generator": "search",
                            "gsrsearch": String(text[start.upperBound...]), "gsrlimit": "1",
                            "prop": "extracts", "explaintext": "1", "exintro": "1"]
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let (data, _) = try? await URLSession.shared.data(from: parts.url!),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pages = (json["query"] as? [String: Any])?["pages"] as? [String: Any],
              let page = pages.values.first as? [String: Any],
              let extract = page["extract"] as? String, let id = page["pageid"] as? Int else { return nil }
        return (String(extract.prefix(4000)), "https://en.wikipedia.org/?curid=\(id)")
    }
}

struct IdeasView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ideas") private var ideas = ""
    @State private var brief = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("App ideas") {
                    TextEditor(text: $ideas).frame(minHeight: 160)
                }
                Section("Brief for Claude") {
                    Button(busy ? "Writing…" : "Turn into a brief") { write() }.disabled(busy || ideas.isEmpty)
                    if !brief.isEmpty {
                        Text(brief).textSelection(.enabled)
                        Button("Copy") { UIPasteboard.general.string = brief }
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    func write() {
        busy = true
        Task {
            do {
                brief = try await AI.onDevice(system: "Turn these notes into a short, clear app brief: purpose, user, features, screens.",
                                              history: [Msg(mine: true, text: ideas)])
            } catch {
                brief = error.localizedDescription
            }
            busy = false
        }
    }
}
