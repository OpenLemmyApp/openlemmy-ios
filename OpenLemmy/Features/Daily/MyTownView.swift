import SwiftUI
import OpenLemmyKit

/// The town picked in My Town, kept on this device only.
enum TownPrefs {
    static let key = "myTown.town"

    static func decode(_ data: Data) -> Town? {
        data.isEmpty ? nil : try? JSONDecoder().decode(Town.self, from: data)
    }

    static func encode(_ town: Town?) -> Data {
        guard let town, let data = try? JSONEncoder().encode(town) else { return Data() }
        return data
    }
}

/// The last weather fetched, so coming back to the page doesn't ask again at once.
@MainActor
private enum WeatherCache {
    static var entries: [Int: Weather] = [:]
    static let freshFor: TimeInterval = 15 * 60

    static func fresh(for town: Town) -> Weather? {
        guard let weather = entries[town.id], Date.now.timeIntervalSince(weather.fetched) < freshFor else { return nil }
        return weather
    }
}

/// Your town: its clock to the second, its weather, and the communities about it.
struct MyTownView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @AppStorage(TownPrefs.key) private var townData = Data()
    @State private var isPicking = false
    @State private var weather: Weather?
    @State private var weatherError: String?
    @State private var communities: [Community] = []
    @State private var isLoadingCommunities = false
    @State private var link: URL?

    private var town: Town? { TownPrefs.decode(townData) }

    var body: some View {
        Group {
            if let town {
                content(town)
            } else {
                ContentUnavailableView {
                    Label("Pick your town", systemImage: "building.2")
                } description: {
                    Text("See its time to the second, its weather and the Lemmy communities about it. The town is kept on this device only.")
                } actions: {
                    Button("Choose town") { isPicking = true }
                        .buttonStyle(.accentProminent)
                }
            }
        }
        .navigationTitle("My Town")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if town != nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Change town", systemImage: "building.2") { isPicking = true }
                        Button("Remove town", systemImage: "trash", role: .destructive) {
                            townData = Data()
                            weather = nil
                            communities = []
                        }
                    } label: {
                        Label("Town", systemImage: "ellipsis")
                    }
                }
            }
        }
        .sheet(isPresented: $isPicking) {
            TownPicker { picked in
                townData = TownPrefs.encode(picked)
            }
        }
        .browserLinks($link)
    }

    private func content(_ town: Town) -> some View {
        List {
            Section {
                TownCard(town: town, weather: weather, error: weatherError)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } footer: {
                Button {
                    link = OpenMeteo.website
                } label: {
                    Text("Weather data by Open-Meteo.com")
                }
                .font(.caption)
                .buttonStyle(.borderless)
                .tint(.secondary)
            }

            Section {
                if isLoadingCommunities, communities.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                } else if communities.isEmpty {
                    Text("No communities about \(town.name) yet. You could start one.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(communities) { community in
                        Button { openRoute(.community(community)) } label: {
                            CommunityRow(community: community).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("Communities about \(town.name)")
            }

            if let code = town.countryCode {
                Section {
                    Button {
                        openRoute(.news(.region))
                    } label: {
                        Label(
                            "News from \(Locale.current.localizedString(forRegionCode: code) ?? town.country ?? code)",
                            systemImage: "newspaper"
                        )
                    }
                }
            }
        }
        .refreshable { await loadWeather(for: town, force: true) }
        .task(id: TownKey(town: town.id, network: app.networkID)) { await loadWeather(for: town, force: false) }
        .task(id: TownKey(town: town.id, network: app.networkID, session: app.sessionID)) { await loadCommunities(for: town) }
    }

    private struct TownKey: Hashable {
        let town: Int
        let network: Int
        var session: String = ""
    }

    private func loadWeather(for town: Town, force: Bool) async {
        if !force, let cached = WeatherCache.fresh(for: town) {
            weather = cached
            return
        }
        // Another town's weather must not stay up while this one loads.
        weather = WeatherCache.entries[town.id]
        do {
            let fetched = try await OpenMeteo.shared.weather(in: town)
            WeatherCache.entries[town.id] = fetched
            weather = fetched
            weatherError = nil
        } catch {
            if let message = error.shownMessage { weatherError = message }
        }
    }

    private func loadCommunities(for town: Town) async {
        guard let client = app.client else { return }
        isLoadingCommunities = true
        defer { isLoadingCommunities = false }
        do {
            let found = try await client.searchCommunities(town.name, limit: 10)
            let showsNSFW = app.me?.showNSFW == true
            communities = found.filter { showsNSFW || !$0.isNSFW }
        } catch {
            communities = []
        }
    }
}

/// The town's name, live clock and weather.
private struct TownCard: View {
    let town: Town
    let weather: Weather?
    let error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(town.name).font(.largeTitle.bold())
                if let place = [town.region, town.country].compactMap({ $0 }).filter({ $0 != town.name }).joined(separator: ", ").nilIfEmpty {
                    Text(place).font(.subheadline).foregroundStyle(.secondary)
                }
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.date, format: Date.FormatStyle(date: .omitted, time: .standard, timeZone: town.timeZone))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(context.date, format: Date.FormatStyle(timeZone: town.timeZone).weekday(.wide).day().month(.wide))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(Self.difference(town.timeZone, at: context.date))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }

            Divider()

            if let weather {
                weatherView(weather)
            } else if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func weatherView(_ weather: Weather) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: weather.condition.symbol(isDay: weather.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 44))
                    .frame(width: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.temperature(weather.temperature))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                    Text(weather.condition.title).font(.subheadline)
                }
                Spacer()
            }
            HStack(spacing: 16) {
                Label("Feels \(Self.temperature(weather.feelsLike))", systemImage: "thermometer.medium")
                Label(Self.wind(weather.wind), systemImage: "wind")
                Label((weather.humidity / 100).formatted(.percent.precision(.fractionLength(0))), systemImage: "humidity")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)

            if !weather.days.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(weather.days.enumerated()), id: \.offset) { index, day in
                        VStack(spacing: 6) {
                            Text(dayName(day, index: index)).font(.caption.weight(.semibold))
                            Image(systemName: day.condition.symbol(isDay: true))
                                .symbolRenderingMode(.multicolor)
                                .font(.title3)
                                .frame(height: 26)
                                .accessibilityLabel(day.condition.title)
                            Text(Self.temperature(day.high)).font(.caption)
                            Text(Self.temperature(day.low)).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func dayName(_ day: Weather.Day, index: Int) -> String {
        if index == 0 { return String(localized: "Today") }
        var calendar = Calendar.current
        calendar.timeZone = town.timeZone
        guard let date = calendar.date(from: day.date) else { return "" }
        return date.formatted(Date.FormatStyle(timeZone: town.timeZone).weekday(.abbreviated))
    }

    /// "9°", the way weather apps write it: whole degrees, in °F where the region uses it,
    /// and never "-0°".
    static func temperature(_ celsius: Double) -> String {
        let usesFahrenheit = Locale.current.measurementSystem == .us
        let value = (usesFahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()
        return "\(Int(value == 0 ? 0 : value))°"
    }

    static func wind(_ kmh: Double) -> String {
        Measurement(value: kmh, unit: UnitSpeed.kilometersPerHour)
            .formatted(.measurement(width: .abbreviated, usage: .wind, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// "3 hours ahead of you", "Same time as you".
    static func difference(_ zone: TimeZone, at date: Date) -> String {
        let seconds = zone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)
        if seconds == 0 { return String(localized: "Same time as you") }
        let span = Duration.seconds(abs(seconds)).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return seconds > 0 ? String(localized: "\(span) ahead of you") : String(localized: "\(span) behind you")
    }
}

/// Finds a town by name through Open-Meteo.
struct TownPicker: View {
    let onPick: (Town) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var towns: [Town] = []
    @State private var isSearching = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(towns) { town in
                        Button {
                            onPick(town)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(town.name).foregroundStyle(.primary)
                                Text([town.region, town.country].compactMap { $0 }.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if isSearching {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if let error {
                        Text(error).foregroundStyle(.secondary)
                    } else if towns.isEmpty, query.trimmingCharacters(in: .whitespaces).count >= 2 {
                        Text("No towns found").foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("The name you type is sent to open-meteo.com to find the town; its weather is then asked for with the town's location. Nothing else about you is sent. With Tor on, it goes through Tor.")
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Town or city")
            .navigationTitle("Choose town")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task(id: query) { await search() }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else {
            towns = []
            error = nil
            return
        }
        // Wait for a pause in typing, so each letter isn't a request.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            towns = try await OpenMeteo.shared.searchTowns(term, language: language)
            error = nil
        } catch {
            if let message = error.shownMessage { self.error = message }
        }
    }
}

extension WeatherCondition {
    var title: String {
        switch self {
        case .clear: String(localized: "Clear sky")
        case .partlyCloudy: String(localized: "Partly cloudy")
        case .cloudy: String(localized: "Cloudy")
        case .fog: String(localized: "Fog")
        case .drizzle: String(localized: "Drizzle")
        case .rain: String(localized: "Rain")
        case .freezingRain: String(localized: "Freezing rain")
        case .snow: String(localized: "Snow")
        case .showers: String(localized: "Showers")
        case .snowShowers: String(localized: "Snow showers")
        case .thunderstorm: String(localized: "Thunderstorm")
        case .unknown: String(localized: "Unknown")
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
