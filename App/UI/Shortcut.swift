import SwiftUI

/// A command that runs with one tap. One that ends with "…" is finished by the user first.
struct Shortcut: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var command: String
    var symbol: String

    static let starters = [
        Shortcut(title: "Co mam dziś w planach?", command: "Sprawdź w kalendarzu, co mam dziś w planach, i streść to.", symbol: "calendar"),
        Shortcut(title: "Co mnie ominęło?", command: "Otwórz Centrum powiadomień i streść najważniejsze powiadomienia. Niczego nie usuwaj.", symbol: "bell.badge"),
        Shortcut(title: "Budzik na…", command: "Włącz budzik na …", symbol: "alarm"),
        Shortcut(title: "Napisz do…", command: "Napisz do …", symbol: "bubble.left")
    ]
}

struct ShortcutEditor: View {
    @State var shortcut: Shortcut
    let isNew: Bool
    let act: (Command) -> Void
    @Environment(\.dismiss) private var dismiss

    private static let symbols = [
        "bolt", "calendar", "bell.badge", "alarm", "timer", "bubble.left", "envelope", "phone", "music.note", "play.rectangle",
        "map", "car", "cart", "fork.knife", "house", "lightbulb", "figure.run", "heart", "cloud.sun", "camera", "photo", "book",
        "newspaper", "folder"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Nazwa") { TextField("Np. Muzyka do biegania", text: $shortcut.title) }
                Section {
                    TextField("Np. Puść w Spotify playlistę Bieganie", text: $shortcut.command, axis: .vertical).lineLimit(2...6)
                } header: { Text("Polecenie") } footer: {
                    Text("Zakończ wielokropkiem …, jeśli chcesz dopisywać resztę za każdym razem.")
                }
                Section("Ikona") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: 8) {
                        ForEach(Self.symbols, id: \.self) { symbol in
                            Button { shortcut.symbol = symbol } label: {
                                Image(systemName: symbol)
                                    .font(.title3)
                                    .foregroundStyle(symbol == shortcut.symbol ? Look.onLive : Color.primary)
                                    .frame(width: 44, height: 44)
                                    .background(symbol == shortcut.symbol ? Look.live : Color.clear, in: .circle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(symbol == shortcut.symbol ? .isSelected : [])
                        }
                    }
                }
                if !isNew {
                    Button("Usuń skrót", role: .destructive) { act(.drop(shortcut.id)); dismiss() }
                }
            }
            .navigationTitle(isNew ? "Nowy skrót" : "Edytuj skrót")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Zapisz", systemImage: "checkmark") { act(.keep(shortcut)); dismiss() }
                        .disabled(shortcut.title.isEmpty || shortcut.command.isEmpty)
                }
            }
        }
        .tint(Look.accent)
    }
}
