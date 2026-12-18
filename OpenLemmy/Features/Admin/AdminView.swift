import SwiftUI
import OpenLemmyKit

/// Everything an admin can do to run the instance.
struct AdminView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                NavigationLink(value: HomeRoute.siteSettings) {
                    Label("Instance settings", systemImage: "gearshape")
                }
                NavigationLink(value: HomeRoute.taglines) {
                    Label("Taglines", systemImage: "text.quote")
                }
                NavigationLink(value: HomeRoute.customEmojis) {
                    Label("Custom emojis", systemImage: "face.smiling")
                }
                NavigationLink(value: HomeRoute.federation) {
                    Label("Federation", systemImage: "point.3.connected.trianglepath.dotted")
                }
                NavigationLink(value: HomeRoute.allMedia) {
                    Label("All media", systemImage: "photo.on.rectangle")
                }
            } header: {
                Text("Instance")
            }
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
                NavigationLink(value: HomeRoute.admins) {
                    Label("Admins", systemImage: "person.badge.shield.checkmark")
                }
            } header: {
                Text("People")
            }
            Section {
                NavigationLink(value: HomeRoute.adminReports) {
                    HStack {
                        Label("Reports for admins", systemImage: "flag")
                        Spacer()
                        if app.moderationCounts.messageReports > 0 {
                            Text(app.moderationCounts.messageReports.compact).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Reports")
            } footer: {
                Text(app.client?.hasCommunityReports == true
                    ? "Reports about private messages and whole communities come only to admins."
                    : "Reports about private messages come only to admins.")
            }
        }
        .navigationTitle(app.activeAccount?.host ?? String(localized: "Admin tools"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
