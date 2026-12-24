import SwiftUI

struct HistoryView: View {
    let jobs: [Job]
    let act: (Command) -> Void
    @State private var search = ""

    private var found: [Job] {
        jobs.reversed().filter { search.isEmpty || ($0.request + " " + ($0.reply ?? "")).localizedStandardContains(search) }
    }

    var body: some View {
        List(found) { job in
            NavigationLink(value: job.id) { JobRow(job: job) }
                .swipeActions {
                    Button("Usuń", systemImage: "trash", role: .destructive) { act(.delete(job.id)) }
                }
        }
        .overlay {
            if jobs.isEmpty {
                ContentUnavailableView("Brak historii", systemImage: "clock", description: Text("Tu pojawią się polecenia i odpowiedzi."))
            } else if found.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .searchable(text: $search, prompt: "Szukaj w historii")
        .navigationTitle("Historia")
    }
}

struct JobRow: View {
    let job: Job

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(job.request).font(.headline).lineLimit(2)
                if let reply = job.reply { Text(reply).font(.subheadline).lineLimit(2) }
                Text(job.started.formatted(.relative(presentation: .named).locale(Locale(identifier: "pl_PL"))) + " · " + job.summary)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let screen = job.lastScreen { PhoneFrame(screen: screen, width: 40) }
        }
    }
}
