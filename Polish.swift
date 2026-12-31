import SwiftUI
import AudioToolbox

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
