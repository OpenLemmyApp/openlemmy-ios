import SwiftUI
import UniformTypeIdentifiers
import OpenLemmyKit

/// Where the user's lemming and the page's look are kept: on this device only.
enum LemmingPrefs {
    static let key = "myLemming.look"
    static let pageTextureOn = "myLemming.pageTextureOn"
    static let pageTexture = "myLemming.pageTexture"
    static let weather = "myLemming.weather"
    /// Accounts left off the shared card, one id per line.
    static let cardHidden = "myLemming.cardHidden"

    static func hiddenIDs(_ stored: String) -> Set<String> {
        Set(stored.split(separator: "\n").map(String.init))
    }

    /// "u/name@host" for each signed-in account the card should name.
    static func cardAccounts(_ accounts: [Account], hidden: String) -> [String] {
        let hiddenIDs = hiddenIDs(hidden)
        var seen = Set<String>()
        return accounts.compactMap { account in
            guard let name = account.username, !hiddenIDs.contains(account.id), seen.insert(account.id).inserted else {
                return nil
            }
            return "u/\(name)@\(account.host)"
        }
    }

    /// The card as the user last set it up, for sharing from elsewhere (a chat).
    /// The saved lemming as a square profile picture, if one is saved.
    @MainActor
    static func savedAvatarPNG() -> Data? {
        guard let look = LemmingLook.decode(UserDefaults.standard.data(forKey: key) ?? Data()) else { return nil }
        return try? LemmingPicture(look: look, kind: .avatar).png()
    }

    @MainActor
    static func savedCardPNG(accounts: [Account]) -> Data? {
        let defaults = UserDefaults.standard
        guard let look = LemmingLook.decode(defaults.data(forKey: key) ?? Data()) else { return nil }
        let lines = cardAccounts(accounts, hidden: defaults.string(forKey: cardHidden) ?? "")
        return try? LemmingPicture(look: look, kind: .card(accounts: lines)).png()
    }
}

/// The lemming's head: its parts stacked into one square picture, with nothing behind.
struct LemmingImage: View {
    let look: LemmingLook
    var blinking = false
    /// Grey whiskers on a white lemming, for a picture that may land on white.
    var softWhiskers = false

    var body: some View {
        ZStack {
            ForEach(look.layers(blinking: blinking, softWhiskers: softWhiskers), id: \.self) { name in
                Image(name).resizable().scaledToFit()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(look.name.isEmpty ? Text("Your lemming") : Text(verbatim: look.name))
    }
}

/// A light pattern of dots or lines, laid over a background.
struct LemmingTextureView: View {
    let texture: LemmingLook.Texture
    /// The distance between dots or lines.
    var spacing: CGFloat = 22
    /// A dot's radius, or a line's width.
    var mark: CGFloat = 1.4

    var body: some View {
        Canvas { context, size in
            switch texture {
            case .none:
                break
            case .dots:
                var y = spacing / 2
                while y < size.height {
                    var x = spacing / 2
                    while x < size.width {
                        context.fill(Path(ellipseIn: CGRect(x: x - mark, y: y - mark, width: mark * 2, height: mark * 2)),
                                     with: .color(.white.opacity(0.2)))
                        x += spacing
                    }
                    y += spacing
                }
            case .grid:
                var lines = Path()
                var x = spacing / 2
                while x < size.width {
                    lines.move(to: CGPoint(x: x, y: 0))
                    lines.addLine(to: CGPoint(x: x, y: size.height))
                    x += spacing
                }
                var y = spacing / 2
                while y < size.height {
                    lines.move(to: CGPoint(x: 0, y: y))
                    lines.addLine(to: CGPoint(x: size.width, y: y))
                    y += spacing
                }
                context.stroke(lines, with: .color(.white.opacity(0.12)), lineWidth: mark * 0.6)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The shared card's background, with its texture. The colours match
/// BACKGROUNDS in design/make_lemming.py.
struct LemmingBackdrop: View {
    let background: LemmingLook.Background
    let texture: LemmingLook.Texture
    var spacing: CGFloat = 22
    var mark: CGFloat = 1.4

    var body: some View {
        ZStack {
            fill
            LemmingTextureView(texture: texture, spacing: spacing, mark: mark)
        }
    }

    @ViewBuilder
    private var fill: some View {
        switch background {
        case .blue:
            LinearGradient(colors: [Color(hex: 0x2E90FF), Color(hex: 0x0060E6)], startPoint: .top, endPoint: .bottom)
        case .sunset:
            LinearGradient(stops: [.init(color: Color(hex: 0xFFB25B), location: 0),
                                   .init(color: Color(hex: 0xFF6A6A), location: 0.55),
                                   .init(color: Color(hex: 0xE5408F), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        case .mint:
            LinearGradient(colors: [Color(hex: 0x4EDBA3), Color(hex: 0x16A06A)], startPoint: .top, endPoint: .bottom)
        case .night:
            Color(hex: 0x1B1E28)
        case .black:
            Color.black
        case .none:
            LinearGradient(colors: [Color(hex: 0x22262F), Color(hex: 0x0D0F17)], startPoint: .top, endPoint: .bottom)
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// A rounded square with the head on black, or on the card's background.
struct LemmingTile: View {
    let look: LemmingLook
    var showsCard = false

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            ZStack {
                if showsCard {
                    LemmingBackdrop(background: look.background, texture: look.texture,
                                    spacing: side / 9, mark: max(side / 140, 0.8))
                } else {
                    Color.black
                }
                LemmingImage(look: look)
            }
            .clipShape(RoundedRectangle(cornerRadius: side * 0.2, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Weather drawn on the My Lemming page, behind the lemming.
enum LemmingWeather: String, CaseIterable {
    /// Nothing falls.
    case none
    /// Rain or snow when it rains or snows in the town picked in My Town.
    case myTown
    case rain
    case snow
}

/// Rain or snow falling, drawn as it goes; still when motion is turned down.
struct WeatherEffectView: View {
    enum Effect { case rain, snow }

    let effect: Effect
    var animated = true

    var body: some View {
        TimelineView(.animation(paused: !animated)) { timeline in
            Canvas { context, size in
                let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 0
                switch effect {
                case .rain: rain(in: &context, size: size, at: t)
                case .snow: snow(in: &context, size: size, at: t)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A steady pseudo-random number in 0..<1 for drop `i`, so drops keep their place.
    private func random(_ i: Int, _ salt: Double) -> Double {
        let x = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }

    private func rain(in context: inout GraphicsContext, size: CGSize, at t: Double) {
        let span = size.height + 80
        var drops = Path()
        for i in 0..<110 {
            let speed = 650 + random(i, 1) * 450
            let length = 12 + random(i, 2) * 16
            let y = (t * speed + random(i, 3) * span).truncatingRemainder(dividingBy: span) - 40
            let x = random(i, 4) * (size.width + 60) - y * 0.12
            drops.move(to: CGPoint(x: x, y: y))
            drops.addLine(to: CGPoint(x: x - length * 0.12, y: y + length))
        }
        context.stroke(drops, with: .color(.white.opacity(0.32)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    private func snow(in context: inout GraphicsContext, size: CGSize, at t: Double) {
        let span = size.height + 20
        for i in 0..<80 {
            let speed = 28 + random(i, 1) * 55
            let radius = 1.4 + random(i, 2) * 2.6
            let y = (t * speed + random(i, 3) * span).truncatingRemainder(dividingBy: span) - 10
            let sway = sin(t * (0.6 + random(i, 5)) + Double(i)) * (6 + random(i, 6) * 10)
            let x = random(i, 4) * size.width + sway
            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(.white.opacity(0.55 + random(i, 7) * 0.35)))
        }
    }
}

extension WeatherCondition {
    /// What My Lemming shows for it, if anything.
    var lemmingEffect: WeatherEffectView.Effect? {
        switch self {
        case .drizzle, .rain, .freezingRain, .showers, .thunderstorm: .rain
        case .snow, .snowShowers: .snow
        default: nil
        }
    }
}

/// My Lemming: your own lemming, big on a black page, with ways to share and change it.
struct MyLemmingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(LemmingPrefs.key) private var lookData = Data()
    @AppStorage(LemmingPrefs.pageTextureOn) private var pageTextureOn = false
    @AppStorage(LemmingPrefs.pageTexture) private var pageTexture = LemmingLook.Texture.dots
    @AppStorage(LemmingPrefs.weather) private var weatherSetting = LemmingWeather.none
    @AppStorage(LemmingPrefs.cardHidden) private var cardHidden = ""
    @AppStorage(TownPrefs.key) private var townData = Data()
    @State private var isEditing = false
    @State private var isShowingSettings = false
    @State private var buttonsHidden = false
    @State private var blinking = false
    @State private var townEffect: WeatherEffectView.Effect?
    /// Small pictures for the share sheet, drawn when the look changes.
    @State private var previews: (card: Image, lemming: Image)?

    private var look: LemmingLook? { LemmingLook.decode(lookData) }

    private var weatherEffect: WeatherEffectView.Effect? {
        switch weatherSetting {
        case .none: nil
        case .myTown: townEffect
        case .rain: .rain
        case .snow: .snow
        }
    }

    private var cardAccounts: [String] {
        LemmingPrefs.cardAccounts(app.accounts.accounts, hidden: cardHidden)
    }

    var body: some View {
        Group {
            if let look {
                content(look)
            } else {
                ContentUnavailableView {
                    Label("Make your lemming", systemImage: "face.smiling")
                } description: {
                    Text("Pick its fur, eyes, mouth, glasses and hat, give it a name and share it. It stays on this device.")
                } actions: {
                    Button("Make my lemming") { isEditing = true }
                        .buttonStyle(.accentProminent)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Color.black
                if pageTextureOn { LemmingTextureView(texture: pageTexture) }
                if let weatherEffect {
                    WeatherEffectView(effect: weatherEffect, animated: !reduceMotion)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.6), value: weatherEffect)
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        // With the buttons put away the lemming has the whole screen, tab bar and all.
        .toolbarVisibility(buttonsHidden ? .hidden : .automatic, for: .tabBar)
        .animation(.snappy, value: buttonsHidden)
        .navigationTitle("My Lemming")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
            }
        }
        .sheet(isPresented: $isEditing) {
            LemmingEditor(original: look) { saved in
                lookData = saved?.encoded() ?? Data()
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            LemmingPageSettings()
        }
        .task(id: TownWeatherKey(setting: weatherSetting, town: townData)) {
            await loadTownWeather()
        }
    }

    private struct TownWeatherKey: Hashable {
        let setting: LemmingWeather
        let town: Data
    }

    /// The town's weather, from My Town's cache when it is fresh.
    private func loadTownWeather() async {
        guard weatherSetting == .myTown, let town = TownPrefs.decode(townData) else {
            townEffect = nil
            return
        }
        if let cached = WeatherCache.fresh(for: town) {
            townEffect = cached.condition.lemmingEffect
            return
        }
        if let fetched = try? await OpenMeteo.shared.weather(in: town) {
            WeatherCache.entries[town.id] = fetched
            townEffect = fetched.condition.lemmingEffect
        }
    }

    private func content(_ look: LemmingLook) -> some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            LemmingImage(look: look, blinking: blinking)
                .frame(maxWidth: buttonsHidden ? 460 : 380)
                .onTapGesture { blink() }
                // The face sits high in its square; bring the name up to it.
                .padding(.bottom, -40)

            Text(look.name.isEmpty ? String(localized: "Your lemming") : look.name)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)

            if buttonsHidden {
                Button {
                    withAnimation(.snappy) { buttonsHidden = false }
                } label: {
                    Image(systemName: "chevron.compact.up")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 96, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show buttons")
            } else {
                buttons(look)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        // Swipe the buttons away to see the lemming alone; swipe up to bring them back.
        .gesture(DragGesture(minimumDistance: 24).onEnded { value in
            if value.translation.height > 60, !buttonsHidden {
                withAnimation(.snappy) { buttonsHidden = true }
            } else if value.translation.height < -60, buttonsHidden {
                withAnimation(.snappy) { buttonsHidden = false }
            }
        })
        .task(id: LookKey(look: look, accounts: cardAccounts)) {
            // After the page has slid in, so opening it stays smooth.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            previews = (LemmingPicture(look: look, kind: .card(accounts: cardAccounts)).thumbnail(),
                        LemmingPicture(look: look, kind: .lemming).thumbnail())
            // Now and then it blinks, unless motion is turned down.
            guard look.canBlink, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.5...5.5)))
                guard !Task.isCancelled else { return }
                blink()
            }
        }
    }

    private struct LookKey: Hashable {
        let look: LemmingLook
        let accounts: [String]
    }

    private func buttons(_ look: LemmingLook) -> some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { buttonsHidden = true }
            } label: {
                Image(systemName: "chevron.compact.down")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 96, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide buttons")

            ShareLink(
                item: LemmingPicture(look: look, kind: .card(accounts: cardAccounts)),
                preview: SharePreview(Text("My lemming card"), image: previews?.card ?? Image(systemName: "rectangle.portrait"))
            ) {
                Label("Share card", systemImage: "rectangle.portrait.on.rectangle.portrait")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.accentProminent)

            ShareLink(
                item: LemmingPicture(look: look, kind: .lemming),
                preview: SharePreview(Text(look.name.isEmpty ? String(localized: "Your lemming") : look.name),
                                      image: previews?.lemming ?? Image(systemName: "face.smiling"))
            ) {
                Label("Share lemming", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.primary)

            Button {
                isEditing = true
            } label: {
                Label {
                    Text("Edit")
                } icon: {
                    Image(systemName: "pencil").imageScale(.large)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.primary)
        }
        .controlSize(.large)
        .frame(maxWidth: 360)
    }

    private func blink() {
        guard look?.canBlink == true else { return }
        blinking = true
        Task {
            try? await Task.sleep(for: .milliseconds(140))
            blinking = false
        }
    }
}

/// How the My Lemming page looks, and which accounts the shared card names.
struct LemmingPageSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LemmingPrefs.pageTextureOn) private var textureOn = false
    @AppStorage(LemmingPrefs.pageTexture) private var texture = LemmingLook.Texture.dots
    @AppStorage(LemmingPrefs.weather) private var weather = LemmingWeather.none
    @AppStorage(LemmingPrefs.cardHidden) private var cardHidden = ""
    @AppStorage(TownPrefs.key) private var townData = Data()

    private var signedIn: [Account] {
        var seen = Set<String>()
        return app.accounts.accounts.filter { !$0.isGuest && seen.insert($0.id).inserted }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Background texture", isOn: $textureOn.animation())
                    if textureOn {
                        Picker("Pattern", selection: $texture.animation()) {
                            Text("Dots").tag(LemmingLook.Texture.dots)
                            Text("Grid").tag(LemmingLook.Texture.grid)
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Weather", selection: $weather) {
                        Text("None").tag(LemmingWeather.none)
                        Text("Like My Town").tag(LemmingWeather.myTown)
                        Text("Rain").tag(LemmingWeather.rain)
                        Text("Snow").tag(LemmingWeather.snow)
                    }
                } header: {
                    Text("Page")
                } footer: {
                    if weather == .myTown, TownPrefs.decode(townData) == nil {
                        Text("Pick a town in My Town first. Until then nothing falls.")
                    } else {
                        Text("Only on this page. The shared card's background and texture are chosen in Edit.")
                    }
                }

                Section {
                    if signedIn.isEmpty {
                        Text("Sign in to put your account on the card.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(signedIn) { account in
                        Toggle(isOn: shown(account)) {
                            Text(verbatim: "u/\(account.username ?? "")@\(account.host)")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                } header: {
                    Text("Accounts on the card")
                } footer: {
                    Text("The shared card names the accounts turned on here.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func shown(_ account: Account) -> Binding<Bool> {
        Binding {
            !LemmingPrefs.hiddenIDs(cardHidden).contains(account.id)
        } set: { show in
            var hidden = LemmingPrefs.hiddenIDs(cardHidden)
            if show { hidden.remove(account.id) } else { hidden.insert(account.id) }
            cardHidden = hidden.sorted().joined(separator: "\n")
        }
    }
}

// MARK: Sharing

/// The lemming as a PNG, drawn when the share sheet asks for it.
struct LemmingPicture: Transferable {
    enum Kind: Sendable {
        /// The head alone, with nothing behind it.
        case lemming
        /// A card with the lemming, its name, the accounts and the app's name.
        case card(accounts: [String])
        /// A square for a profile picture: the head on the card's background.
        case avatar
    }

    let look: LemmingLook
    let kind: Kind

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in
            try await picture.png()
        }
        .suggestedFileName { picture in
            let name = picture.look.name.isEmpty ? "lemming" : picture.look.name
            if case .card = picture.kind { return "\(name)-card.png" }
            return "\(name).png"
        }
    }

    struct RenderFailed: Error {}

    /// A small copy for the share sheet's preview.
    @MainActor
    func thumbnail() -> Image {
        guard let data = try? png(scale: 0.25), let image = UIImage(data: data) else { return Image(systemName: "photo") }
        return Image(uiImage: image)
    }

    @MainActor
    func png(scale: CGFloat = 1) throws -> Data {
        let renderer: ImageRenderer<AnyView>
        switch kind {
        case .lemming:
            renderer = ImageRenderer(content: AnyView(
                LemmingImage(look: look, softWhiskers: true).frame(width: 1024, height: 1024)))
        case let .card(accounts):
            renderer = ImageRenderer(content: AnyView(LemmingCard(look: look, accounts: accounts)))
        case .avatar:
            // Room around the head, so a round crop doesn't cut the ears.
            renderer = ImageRenderer(content: AnyView(
                ZStack {
                    LemmingBackdrop(background: look.background, texture: look.texture, spacing: 52, mark: 4.2)
                    LemmingImage(look: look, softWhiskers: true)
                        .frame(width: 760, height: 760)
                        .offset(y: 24)
                }
                .frame(width: 1024, height: 1024)))
        }
        renderer.scale = scale
        renderer.isOpaque = false
        guard let image = renderer.uiImage, let data = image.pngData() else { throw RenderFailed() }
        return data
    }
}

/// The shareable card: 1080 × 1350, the shape social apps show whole.
struct LemmingCard: View {
    let look: LemmingLook
    let accounts: [String]

    var body: some View {
        ZStack {
            LemmingBackdrop(background: look.background, texture: look.texture, spacing: 54, mark: 4.5)
            VStack(spacing: 28) {
                Spacer(minLength: 0)
                LemmingImage(look: look)
                    .frame(width: 860, height: 860)
                    .shadow(color: .black.opacity(0.22), radius: 30, y: 16)
                    // The face sits high in its square; pull the name up to it.
                    .padding(.bottom, -120)
                VStack(spacing: 10) {
                    Text(look.name.isEmpty ? String(localized: "My lemming") : look.name)
                        .font(.system(size: 88, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    // Each account on its own line, smaller when there are many.
                    VStack(spacing: 4) {
                        ForEach(accounts, id: \.self) { line in
                            Text(verbatim: line)
                                .font(.system(size: accounts.count > 3 ? 30 : 40, weight: .medium, design: .rounded))
                                .opacity(0.85)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    Image("LemmingBadge").resizable().scaledToFit().frame(width: 52, height: 52)
                    Text(verbatim: "OpenLemmy")
                        .font(.system(size: 38, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .opacity(0.9)
                .padding(.bottom, 56)
            }
            .padding(.horizontal, 80)
        }
        .frame(width: 1080, height: 1350)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: Editing

/// Change the lemming part by part, with a live preview.
struct LemmingEditor: View {
    let original: LemmingLook?
    /// The new look, or nil when the lemming was deleted.
    let onSave: (LemmingLook?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LemmingLook
    @State private var part: Part = .fur
    @State private var isConfirmingDelete = false

    init(original: LemmingLook?, onSave: @escaping (LemmingLook?) -> Void) {
        self.original = original
        self.onSave = onSave
        _draft = State(initialValue: original ?? LemmingLook())
    }

    enum Part: CaseIterable, Hashable {
        case fur, gel, eyes, mouth, cheeks, glasses, hat, background, texture

        /// Parts only the shared card shows.
        var isCardOnly: Bool { self == .background || self == .texture }

        var title: String {
            switch self {
            case .fur: String(localized: "Fur")
            case .gel: String(localized: "Eye colour")
            case .eyes: String(localized: "Eyes")
            case .mouth: String(localized: "Mouth")
            case .cheeks: String(localized: "Cheeks")
            case .glasses: String(localized: "Glasses")
            case .hat: String(localized: "Hat")
            case .background: String(localized: "Background")
            case .texture: String(localized: "Texture")
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LemmingTile(look: draft, showsCard: part.isCardOnly)
                    .frame(width: 190, height: 190)
                    .padding(.top, 8)
                    .animation(.snappy, value: draft)

                TextField("Name", text: Binding(
                    get: { draft.name },
                    set: { draft.name = String($0.prefix(LemmingLook.nameLimit)) }
                ))
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .padding(.horizontal, 40)
                .padding(.vertical, 12)

                partPicker

                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12)], spacing: 14) {
                        options
                    }
                    .padding(16)

                    if part.isCardOnly {
                        Text("Only on the shared card. In the app, your lemming stays on black.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 16)
                    }

                    if original != nil {
                        Button("Delete lemming", role: .destructive) { isConfirmingDelete = true }
                            .padding(.bottom, 24)
                    }
                    // Room to scroll clear of the dice floating at the bottom.
                    Color.clear.frame(height: 72)
                }
            }
            .navigationTitle(original == nil ? "New lemming" : "Edit lemming")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = draft
                        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(saved)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Surprise me", systemImage: "dice") {
                        var generator = SystemRandomNumberGenerator()
                        withAnimation(.snappy) { draft = draft.shuffled(using: &generator) }
                    }
                    .labelStyle(.titleAndIcon)
                }
            }
            .confirmationDialog("Delete your lemming?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    onSave(nil)
                    dismiss()
                }
            } message: {
                Text("It is only on this device, so it can't be brought back.")
            }
        }
        .interactiveDismissDisabled(draft != (original ?? LemmingLook()))
    }

    private var partPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Part.allCases, id: \.self) { item in
                    Button {
                        part = item
                    } label: {
                        Text(item.title)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(part == item ? Color(.systemBackground) : .primary)
                            .background(part == item ? Color.primary : Color(.secondarySystemBackground), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(part == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var options: some View {
        switch part {
        case .fur: choices(LemmingLook.Fur.allCases, \.fur)
        case .gel: choices(LemmingLook.Gel.allCases, \.gel)
        case .eyes: choices(LemmingLook.Eyes.allCases, \.eyes)
        case .mouth: choices(LemmingLook.Mouth.allCases, \.mouth)
        case .cheeks: choices(LemmingLook.Cheeks.allCases, \.cheeks)
        case .glasses: choices(LemmingLook.Glasses.allCases, \.glasses)
        case .hat: choices(LemmingLook.Hat.allCases, \.hat)
        case .background: choices(LemmingLook.Background.allCases, \.background)
        case .texture: choices(LemmingLook.Texture.allCases, \.texture)
        }
    }

    private func choices<Value: LemmingPart>(_ values: [Value], _ path: WritableKeyPath<LemmingLook, Value>) -> some View {
        ForEach(values, id: \.self) { value in
            let selected = draft[keyPath: path] == value
            Button {
                withAnimation(.snappy) { draft[keyPath: path] = value }
            } label: {
                VStack(spacing: 6) {
                    LemmingTile(look: draft.with(path, value), showsCard: part.isCardOnly)
                        .padding(3)
                        .overlay {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                        }
                    Text(value.title)
                        .font(.caption)
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(value.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

extension LemmingLook {
    func with<Value>(_ path: WritableKeyPath<LemmingLook, Value>, _ value: Value) -> LemmingLook {
        var copy = self
        copy[keyPath: path] = value
        return copy
    }
}

// MARK: Names of the parts

protocol LemmingPart: Hashable {
    var title: String { get }
}

extension LemmingLook.Fur: LemmingPart {
    var title: String {
        switch self {
        case .white: String(localized: "White")
        case .sand: String(localized: "Sand")
        case .grey: String(localized: "Grey")
        case .charcoal: String(localized: "Charcoal")
        case .orange: String(localized: "Orange")
        case .pink: String(localized: "Pink")
        }
    }
}

extension LemmingLook.Gel: LemmingPart {
    var title: String {
        switch self {
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .green: String(localized: "Green")
        case .teal: String(localized: "Teal")
        case .orange: String(localized: "Orange")
        case .red: String(localized: "Red")
        case .pink: String(localized: "Pink")
        case .gold: String(localized: "Gold")
        case .graphite: String(localized: "Black")
        case .ice: String(localized: "Ice")
        }
    }
}

extension LemmingLook.Eyes: LemmingPart {
    var title: String {
        switch self {
        case .normal: String(localized: "Normal")
        case .wink: String(localized: "Wink")
        case .happy: String(localized: "Happy")
        case .sleepy: String(localized: "Sleepy")
        case .surprised: String(localized: "Surprised")
        case .angry: String(localized: "Angry")
        case .hearts: String(localized: "Hearts")
        case .stars: String(localized: "Stars")
        }
    }
}

extension LemmingLook.Mouth: LemmingPart {
    var title: String {
        switch self {
        case .classic: String(localized: "Classic")
        case .smile: String(localized: "Smile")
        case .cat: String(localized: "Cat")
        case .grin: String(localized: "Laugh")
        case .tongue: String(localized: "Tongue")
        case .o: String(localized: "Oh")
        case .flat: String(localized: "Flat")
        }
    }
}

extension LemmingLook.Cheeks: LemmingPart {
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .blush: String(localized: "Blush")
        case .freckles: String(localized: "Freckles")
        }
    }
}

extension LemmingLook.Glasses: LemmingPart {
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .round: String(localized: "Round")
        case .sun: String(localized: "Sunglasses")
        case .nerd: String(localized: "Nerd")
        case .monocle: String(localized: "Monocle")
        }
    }
}

extension LemmingLook.Hat: LemmingPart {
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .beanie: String(localized: "Beanie")
        case .cap: String(localized: "Cap")
        case .crown: String(localized: "Crown")
        case .party: String(localized: "Party")
        case .santa: String(localized: "Santa")
        }
    }
}

extension LemmingLook.Background: LemmingPart {
    var title: String {
        switch self {
        case .blue: String(localized: "Blue")
        case .sunset: String(localized: "Sunset")
        case .mint: String(localized: "Mint")
        case .night: String(localized: "Night")
        case .black: String(localized: "Black")
        case .none: String(localized: "Dark")
        }
    }
}

extension LemmingLook.Texture: LemmingPart {
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .dots: String(localized: "Dots")
        case .grid: String(localized: "Grid")
        }
    }
}
