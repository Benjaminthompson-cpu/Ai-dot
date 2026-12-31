import SwiftUI
import AudioToolbox
import AVFoundation

struct Backdrop: View {
    @AppStorage("colour") private var colour = "Purple"
    var body: some View {
        LinearGradient(colors: Look.gradient(colour).map { $0.opacity(0.22) }, startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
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
            for name in ["Groq", "OpenRouter", "Apple"] {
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
            for engine in ["Groq", "OpenRouter", "Apple"] {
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
