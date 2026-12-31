import SwiftUI
import LocalAuthentication

enum Memory {
    static var all: [String] {
        (UserDefaults.standard.string(forKey: "memories") ?? "").split(separator: "\n").map(String.init)
    }
    static func save(_ list: [String]) {
        UserDefaults.standard.set(list.joined(separator: "\n"), forKey: "memories")
    }
    static func add(_ fact: String) {
        save(all + [fact.replacingOccurrences(of: "\n", with: " ")])
    }
}

struct MemoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var items = Memory.all
    @State private var new = ""

    var body: some View {
        NavigationStack {
            List {
                HStack {
                    TextField("Add something to remember", text: $new)
                    Button("Add") {
                        Memory.add(new)
                        items = Memory.all
                        new = ""
                    }
                    .disabled(new.isEmpty)
                }
                ForEach(Array(items.enumerated()), id: \.offset) { Text($0.element) }
                    .onDelete {
                        items.remove(atOffsets: $0)
                        Memory.save(items)
                    }
            }
            .navigationTitle("Memory")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

// Covers the app until Face ID or your passcode succeeds
struct FaceLock: ViewModifier {
    @AppStorage("faceLock") private var on = false
    @Environment(\.scenePhase) private var phase
    @State private var unlocked = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if on && !unlocked {
                    ZStack {
                        Rectangle().fill(.background).ignoresSafeArea()
                        Button("Unlock your dot") { unlock() }.buttonStyle(.glassProminent)
                    }
                }
            }
            .task { if on { unlock() } }
            .onChange(of: phase) {
                if phase == .background { unlocked = false }
            }
    }

    func unlock() {
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your dot") { success, _ in
            DispatchQueue.main.async { unlocked = success }
        }
    }
}
