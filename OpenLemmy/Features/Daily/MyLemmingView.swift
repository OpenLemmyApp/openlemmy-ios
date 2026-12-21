import SwiftUI
import UniformTypeIdentifiers
import OpenLemmyKit

/// Where the user's lemming is kept: on this device only.
enum LemmingPrefs {
    static let key = "myLemming.look"
}

/// The lemming's parts stacked into one square picture.
struct LemmingImage: View {
    let look: LemmingLook
    var blinking = false

    var body: some View {
        ZStack {
            ForEach(look.layers(blinking: blinking), id: \.self) { name in
                Image(name).resizable().scaledToFit()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .modifier(SquircleClip(active: look.background != .none))
        .accessibilityElement()
        .accessibilityLabel(look.name.isEmpty ? Text("Your lemming") : Text(verbatim: look.name))
    }
}

/// Rounds the corners in proportion to the size, like an app icon.
private struct SquircleClip: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.mask {
                GeometryReader { proxy in
                    RoundedRectangle(cornerRadius: proxy.size.width * 0.2, style: .continuous)
                }
            }
        } else {
            content
        }
    }
}

/// My Lemming: your own lemming, big, with ways to share and change it.
struct MyLemmingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(LemmingPrefs.key) private var lookData = Data()
    @State private var isEditing = false
    @State private var blinking = false
    /// Small pictures for the share sheet, drawn when the look changes.
    @State private var previews: (card: Image, lemming: Image)?

    private var look: LemmingLook? { LemmingLook.decode(lookData) }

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
        .navigationTitle("My Lemming")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if look != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit", systemImage: "pencil") { isEditing = true }
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            LemmingEditor(original: look) { saved in
                lookData = saved?.encoded() ?? Data()
            }
        }
    }

    private func content(_ look: LemmingLook) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                LemmingImage(look: look, blinking: blinking)
                    .frame(maxWidth: 360)
                    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                    .padding(.top, 12)
                    .onTapGesture { blink() }

                Text(look.name.isEmpty ? String(localized: "Your lemming") : look.name)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)

                VStack(spacing: 12) {
                    ShareLink(
                        item: LemmingPicture(look: look, kind: .card(account: accountLine)),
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
                        Label("Edit", systemImage: "pencil").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.primary)
                }
                .controlSize(.large)
                .frame(maxWidth: 360)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .task(id: look) {
            // After the page has slid in, so opening it stays smooth.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            previews = (LemmingPicture(look: look, kind: .card(account: accountLine)).thumbnail(),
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

    private func blink() {
        guard look?.canBlink == true else { return }
        blinking = true
        Task {
            try? await Task.sleep(for: .milliseconds(140))
            blinking = false
        }
    }

    /// "name@host" for the card, when signed in.
    private var accountLine: String? {
        guard let account = app.activeAccount, !account.isGuest, let name = account.username else { return nil }
        return "@\(name)@\(account.host)"
    }
}

// MARK: Sharing

/// The lemming as a PNG, drawn when the share sheet asks for it.
struct LemmingPicture: Transferable {
    enum Kind: Sendable {
        /// The lemming alone, its background included (or none).
        case lemming
        /// A card with the lemming, its name, the account and the app's name.
        case card(account: String?)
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
            renderer = ImageRenderer(content: AnyView(LemmingImage(look: look).frame(width: 1024, height: 1024)))
        case let .card(account):
            renderer = ImageRenderer(content: AnyView(LemmingCard(look: look, account: account)))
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
    let account: String?

    var body: some View {
        var bare = look
        bare.background = .none
        return ZStack {
            background
            VStack(spacing: 28) {
                Spacer(minLength: 0)
                // Without its square, so the lemming stands on the card itself; white
                // whiskers stay white there.
                ZStack {
                    ForEach(bare.layers().map { $0 == "Lemming-whiskers-soft" ? "Lemming-whiskers" : $0 }, id: \.self) {
                        Image($0).resizable().scaledToFit()
                    }
                }
                .frame(width: 860, height: 860)
                .shadow(color: .black.opacity(0.22), radius: 30, y: 16)
                // The face sits high in its square; pull the name up to it.
                .padding(.bottom, -120)
                VStack(spacing: 10) {
                    Text(look.name.isEmpty ? String(localized: "My lemming") : look.name)
                        .font(.system(size: 88, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let account {
                        Text(verbatim: account)
                            .font(.system(size: 40, weight: .medium, design: .rounded))
                            .opacity(0.85)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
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

    @ViewBuilder
    private var background: some View {
        if look.background == .none {
            LinearGradient(colors: [Color(red: 0.13, green: 0.15, blue: 0.2), Color(red: 0.05, green: 0.06, blue: 0.09)],
                           startPoint: .top, endPoint: .bottom)
        } else {
            Image("Lemming-bg-\(look.background.rawValue)")
                .resizable()
                .scaledToFill()
                .frame(width: 1080, height: 1350)
                .clipped()
        }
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
        case fur, gel, eyes, mouth, cheeks, glasses, hat, background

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
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LemmingImage(look: draft)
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

                    if original != nil {
                        Button("Delete lemming", role: .destructive) { isConfirmingDelete = true }
                            .padding(.bottom, 24)
                    }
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
        }
    }

    private func choices<Value: LemmingPart>(_ values: [Value], _ path: WritableKeyPath<LemmingLook, Value>) -> some View {
        ForEach(values, id: \.self) { value in
            let selected = draft[keyPath: path] == value
            Button {
                withAnimation(.snappy) { draft[keyPath: path] = value }
            } label: {
                VStack(spacing: 6) {
                    LemmingImage(look: draft.with(path, value))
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
        case .none: String(localized: "Transparent")
        }
    }
}
