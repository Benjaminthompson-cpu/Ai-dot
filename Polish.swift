import SwiftUI
import AudioToolbox
import AVFoundation

struct Theme {
    static let names = ["Classic", "Midnight Glass", "Aurora", "Pearl", "Black & Gold"]
    let background: [Color]
    let orb: [Color]
    let accent: Color
    let scheme: ColorScheme?

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    static func named(_ name: String, colour: String) -> Theme {
        switch name {
        case "Midnight Glass":
            return Theme(background: [rgb(14, 16, 34), rgb(4, 5, 12)], orb: [rgb(90, 110, 255), rgb(170, 80, 230)], accent: rgb(130, 125, 255), scheme: .dark)
        case "Aurora":
            return Theme(background: [rgb(20, 60, 90), rgb(45, 20, 75)], orb: [rgb(60, 220, 190), rgb(110, 100, 245)], accent: rgb(45, 200, 180), scheme: .dark)
        case "Pearl":
            return Theme(background: [rgb(252, 250, 247), rgb(234, 230, 240)], orb: [rgb(255, 190, 170), rgb(170, 160, 245)], accent: rgb(115, 95, 200), scheme: .light)
        case "Black & Gold":
            return Theme(background: [rgb(18, 17, 15), .black], orb: [rgb(245, 210, 130), rgb(160, 115, 45)], accent: rgb(215, 175, 95), scheme: .dark)
        default:
            return Theme(background: Look.gradient(colour).map { $0.opacity(0.22) }, orb: Look.gradient(colour), accent: .blue, scheme: nil)
        }
    }
}

struct Backdrop: View {
    @AppStorage("colour") private var colour = "Purple"
    @AppStorage("theme") private var theme = "Classic"
    var body: some View {
        LinearGradient(colors: Theme.named(theme, colour: colour).background, startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

struct ThemeStyle: ViewModifier {
    @AppStorage("theme") private var theme = "Classic"
    func body(content: Content) -> some View {
        let look = Theme.named(theme, colour: "Purple")
        content.tint(look.accent).preferredColorScheme(look.scheme)
    }
}

// Glass message bubble. New replies type themselves out.
struct Bubble: View {
    let message: Msg
    let typeOut: Bool
    @State private var shown: Int?

    var body: some View {
        let text = String(message.text.prefix(shown ?? message.text.count))
        let styled = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        Text(styled)
            .padding(12)
            .glassEffect(message.mine ? .regular.tint(.blue.opacity(0.35)) : .regular, in: .rect(cornerRadius: 18))
            .contextMenu { Button("Copy") { UIPasteboard.general.string = message.text } }
            .task {
                guard typeOut, !message.mine, shown == nil else { return }
                var count = 0
                while count < message.text.count && !Task.isCancelled {
                    shown = count
                    count += max(2, message.text.count / 150)
                    try? await Task.sleep(for: .milliseconds(20))
                }
                shown = nil
            }
    }
}

enum Chime {
    static func play() { AudioServicesPlaySystemSound(1104) }
}

struct WelcomeView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dotName") private var name = "Dot"
    @AppStorage("colour") private var colour = "Purple"

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 20) {
                DotFace(busy: false)
                Text("Meet your dot").font(.largeTitle.bold())
                TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                Picker("Colour", selection: $colour) { ForEach(Look.colours, id: \.self) { Text($0) } }
                    .pickerStyle(.segmented)
                Button("Let's go") { dismiss() }.buttonStyle(.glassProminent)
            }
            .padding(30)
        }
    }
}

extension AI {
    static func ask(_ name: String, system: String, history: [Msg]) async throws -> String {
        if name == "Apple" { return try await onDevice(system: system, history: history) }
        if name == "Server" {
            let address = (UserDefaults.standard.string(forKey: "serverURL") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let password = Keys.load("Server")
            guard address.hasPrefix("https://"), URL(string: address) != nil, !password.isEmpty else {
                throw Failure(errorDescription: "Add your server address and password in Settings")
            }
            var asked = history
            if UserDefaults.standard.bool(forKey: "webSearch"), let last = asked.last, last.mine,
               !last.text.lowercased().hasPrefix("search") {
                asked[asked.count - 1] = Msg(mine: true, text: "search " + last.text)
            }
            return try await online(url: address, key: password, model: "server", system: system, history: asked)
        }
        let groq = name == "Groq"
        let key = Keys.load(name)
        if key.isEmpty { throw Failure(errorDescription: "No key in Settings") }
        let model = UserDefaults.standard.string(forKey: groq ? "groqModel" : "routerModel")
            ?? (groq ? "openai/gpt-oss-20b" : "openrouter/free")
        return try await online(
            url: groq ? "https://api.groq.com/openai/v1/chat/completions" : "https://openrouter.ai/api/v1/chat/completions",
            key: key, model: model, system: system, history: history)
    }

    // Parallel mode: every AI answers at once
    static func askAll(system: String, history: [Msg]) async -> [Msg] {
        await withTaskGroup(of: Msg.self) { group in
            for name in ["Server", "Groq", "OpenRouter", "Apple"] {
                group.addTask {
                    do {
                        let text = try await ask(name, system: system, history: history)
                        return Msg(mine: false, text: text, source: name)
                    } catch {
                        return Msg(mine: false, text: error.localizedDescription, source: name + " (failed)")
                    }
                }
            }
            var replies: [Msg] = []
            for await reply in group { replies.append(reply) }
            return replies
        }
    }
}

// Talk back and forth with no tapping. Tap the dot to interrupt it.
struct LiveView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ear = Listener()
    @State private var voice = AVSpeechSynthesizer()
    @State private var history: [Msg] = []
    @State private var caption = "Start talking"
    @State private var busy = false
    @AppStorage("dotName") private var name = "Dot"

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 30) {
                Spacer()
                DotFace(busy: busy, listening: ear.listening)
                    .scaleEffect(2)
                    .simultaneousGesture(TapGesture().onEnded { voice.stopSpeaking(at: .immediate) })
                Spacer()
                ScrollView {
                    Text(ear.partial.isEmpty ? caption : ear.partial).font(.title3).multilineTextAlignment(.center)
                }
                .frame(maxHeight: 200)
                if !ear.problem.isEmpty { Text(ear.problem).foregroundStyle(.red) }
                Button("End") { dismiss() }.buttonStyle(.glassProminent)
            }
            .padding(30)
        }
        .onChange(of: ear.heard) { answer() }
        .onDisappear {
            ear.stop()
            voice.stopSpeaking(at: .immediate)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.6))
                if !busy && !voice.isSpeaking && !ear.listening { ear.start() }
            }
        }
    }

    func answer() {
        guard let words = ear.heard?.text, !busy else { return }
        history.append(Msg(mine: true, text: words))
        busy = true
        let system = "You are \(name), in a spoken conversation. Reply in one to three short sentences."
        Task {
            var reply = "Sorry, I couldn't answer."
            for engine in ["Server", "Groq", "OpenRouter", "Apple"] {
                if let text = try? await AI.ask(engine, system: system, history: history) {
                    reply = text
                    break
                }
            }
            guard !Task.isCancelled else { return }
            history.append(Msg(mine: false, text: reply))
            caption = reply
            voice.speak(Look.utterance(reply))
            busy = false
        }
    }
}
