import SwiftUI
import AVFoundation
import EventKit
import AppIntents

enum Look {
    static let colours = ["Purple", "Green", "Orange", "Pink"]
    static func gradient(_ name: String) -> [Color] {
        switch name {
        case "Green": return [.mint, .green]
        case "Orange": return [.yellow, .orange]
        case "Pink": return [.pink, .red]
        default: return [.blue, .purple]
        }
    }
    static func utterance(_ text: String, language: String? = nil) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        if let language {
            u.voice = AVSpeechSynthesisVoice(language: language)
        } else if let id = UserDefaults.standard.string(forKey: "voiceID"), !id.isEmpty {
            u.voice = AVSpeechSynthesisVoice(identifier: id)
        }
        return u
    }
}

struct PersonaliseView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dotName") private var name = "Dot"
    @AppStorage("colour") private var colour = "Purple"
    @AppStorage("voiceID") private var voiceID = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Colour", selection: $colour) { ForEach(Look.colours, id: \.self) { Text($0) } }
                Picker("Voice", selection: $voiceID) {
                    Text("Default").tag("")
                    ForEach(AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }, id: \.identifier) {
                        Text("\($0.name) (\($0.language))").tag($0.identifier)
                    }
                }
            }
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct SavedChat: Identifiable, Codable {
    var id = UUID()
    let messages: [Msg]
    var title: String { String((messages.first(where: { $0.mine })?.text ?? "Chat").prefix(50)) }
}

struct ChatsView: View {
    @Binding var messages: [Msg]
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chats") private var data = Data()
    @AppStorage("chat") private var current = Data()
    @State private var search = ""

    var chats: [SavedChat] { (try? JSONDecoder().decode([SavedChat].self, from: data)) ?? [] }
    func store(_ list: [SavedChat]) { data = (try? JSONEncoder().encode(list)) ?? Data() }
    func open(_ new: [Msg]) {
        messages = new
        current = (try? JSONEncoder().encode(new)) ?? Data()
        dismiss()
    }

    var body: some View {
        NavigationStack {
            List {
                Button("Save this chat and start a new one") {
                    store([SavedChat(messages: messages)] + chats)
                    open([])
                }
                .disabled(messages.isEmpty)
                ForEach(chats.filter { chat in search.isEmpty || chat.messages.contains { $0.text.localizedCaseInsensitiveContains(search) } }) { chat in
                    Button(chat.title) {
                        var list = chats.filter { $0.id != chat.id }
                        if !messages.isEmpty { list.insert(SavedChat(messages: messages), at: 0) }
                        store(list)
                        open(chat.messages)
                    }
                    .swipeActions { Button("Delete", role: .destructive) { store(chats.filter { $0.id != chat.id }) } }
                }
            }
            .searchable(text: $search)
            .navigationTitle("Saved chats")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

enum Today {
    static func events() async -> String {
        guard UserDefaults.standard.bool(forKey: "useCalendar") else { return "" }
        let store = EKEventStore()
        guard (try? await store.requestFullAccessToEvents()) == true else { return "" }
        let start = Calendar.current.startOfDay(for: .now)
        let search = store.predicateForEvents(withStart: start, end: start.addingTimeInterval(86400), calendars: nil)
        return store.events(matching: search).map { event in
            let time = event.isAllDay ? "All day" : event.startDate.formatted(date: .omitted, time: .shortened)
            return "• \(time): \(event.title ?? "Event")"
        }.joined(separator: "\n")
    }
}

struct TranslatorView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ear = Listener()
    @State private var voice = AVSpeechSynthesizer()
    @State private var text = ""
    @State private var result = ""
    @State private var language = "French"
    let codes = ["French": "fr-FR", "Spanish": "es-ES", "German": "de-DE", "Italian": "it-IT", "Polish": "pl-PL"]

    var body: some View {
        NavigationStack {
            Form {
                Picker("Into", selection: $language) { ForEach(codes.keys.sorted(), id: \.self) { Text($0) } }
                TextField("English to translate", text: $text, axis: .vertical)
                Button(ear.listening ? "Stop" : "Speak") { if ear.listening { ear.finish() } else { ear.start() } }
                Button("Translate") { translate() }.disabled(text.isEmpty)
                if !result.isEmpty { Text(result).textSelection(.enabled) }
                if !ear.problem.isEmpty { Text(ear.problem).foregroundStyle(.red) }
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Translator")
            .toolbar { Button("Done") { dismiss() } }
            .onChange(of: ear.heard) { text = ear.heard?.text ?? ""; translate() }
            .onDisappear { ear.stop() }
        }
    }

    func translate() {
        let target = language
        Task {
            do {
                result = try await AI.onDevice(system: "Translate the user's words into \(target). Reply with the translation only.",
                                               history: [Msg(mine: true, text: text)])
                voice.speak(Look.utterance(result, language: codes[target]))
            } catch {
                result = error.localizedDescription
            }
        }
    }
}

// "Hey Siri, ask Dot" opens the app and starts listening
struct AskDotIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Dot"
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: "listenNow")
        return .result()
    }
}

struct DotShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskDotIntent(), phrases: ["Ask \(.applicationName)"], shortTitle: "Ask Dot", systemImageName: "mic")
    }
}
