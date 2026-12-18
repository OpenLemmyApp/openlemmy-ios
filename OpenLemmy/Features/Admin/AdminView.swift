import SwiftUI
import OpenLemmyKit

/// Everything an admin can do to run the instance.
struct AdminView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                NavigationLink(value: HomeRoute.applications) {
                    HStack {
                        Label("Applications", systemImage: "person.crop.circle.badge.questionmark")
                        Spacer()
                        if app.moderationCounts.applications > 0 {
                            Text(app.moderationCounts.applications.compact).foregroundStyle(.secondary)
                        }
                    }
                }
                NavigationLink(value: HomeRoute.bannedPeople) {
                    Label("Banned people", systemImage: "person.fill.xmark")
                }
            } header: {
                Text("People")
            }
        }
        .navigationTitle(app.activeAccount?.host ?? String(localized: "Admin tools"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
