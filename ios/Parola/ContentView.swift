import SwiftUI
import UIKit
#if canImport(Translation)
import Translation
#endif

struct ContentView: View {
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool
    @State private var languageStatus = "Checking on-device Italian…"
    @State private var translationConfig: TranslationSession.Configuration?

    private let examples = [
        "Good morning",
        "See you tomorrow",
        "How are you?",
        "I'm learning Italian for my family",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    tryCard
                    enableCard
                    translationCard
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Parola")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            await refreshLanguageStatus()
        }
        .modifier(PrepareTranslationModifier(configuration: $translationConfig, status: $languageStatus))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Italian as you type")
                .font(.largeTitle.weight(.bold))
            Text("Type English. The bar above the keys shows Italian for the sentence you are on. Tap the Italian to put it in the field.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }

    private var enableCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Turn on the keyboard")
                .font(.headline)
            numbered(1, "Open Settings → General → Keyboard → Keyboards.")
            numbered(2, "Tap Add New Keyboard and choose Parola.")
            numbered(3, "Tap Parola again and turn on Allow Full Access. The Simulator has no Apple translation models, so this proof of concept uses the network there. On a physical iPhone, Parola prefers on-device translation.")
            numbered(4, "Come back here, tap the field below, then tap the globe key until Parola appears.")
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("open-settings")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var translationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("On-device Italian")
                .font(.headline)
            Text(languageStatus)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Apple’s Translation framework keeps the words on the phone. The keyboard cannot show the download sheet, so this app asks once. Those models are not available in the iOS Simulator.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Prepare English and Italian") {
                #if canImport(Translation)
                if #available(iOS 18.0, *) {
                    if translationConfig == nil {
                        translationConfig = TranslationSession.Configuration(
                            source: Locale.Language(identifier: "en"),
                            target: Locale.Language(identifier: "it")
                        )
                    } else {
                        translationConfig?.invalidate()
                    }
                }
                #endif
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("prepare-translation")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var tryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Try a line")
                .font(.headline)
            Text("Use the Parola keyboard, pause, then tap the Italian bar.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("Type in English", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .padding(12)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .focused($fieldFocused)
                .lineLimit(2...6)
                .accessibilityIdentifier("test-field")
                .textInputAutocapitalization(.sentences)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(examples, id: \.self) { line in
                        Button(line) {
                            draft = line
                            fieldFocused = true
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("example-\(line)")
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func numbered(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.subheadline.weight(.bold))
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.15))
                .clipShape(Circle())
            Text(text)
                .font(.subheadline)
        }
    }

    private func refreshLanguageStatus() async {
        #if targetEnvironment(simulator)
        languageStatus = "Simulator: Apple translation models are not available. Use Full Access so the keyboard can reach a network translator, with a local dictionary as backup."
        return
        #else
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            let availability = LanguageAvailability()
            let status = await availability.status(
                from: Locale.Language(identifier: "en"),
                to: Locale.Language(identifier: "it")
            )
            switch status {
            case .installed:
                languageStatus = "English and Italian are installed. The keyboard can translate on this iPhone."
            case .supported:
                languageStatus = "English to Italian is supported. Download the languages so the keyboard can translate on device."
            case .unsupported:
                languageStatus = "This device does not support English to Italian translation."
            @unknown default:
                languageStatus = "Could not read translation availability."
            }
            return
        }
        #endif
        languageStatus = "On-device translation needs iOS 18 or later."
        #endif
    }
}

private struct PrepareTranslationModifier: ViewModifier {
    @Binding var configuration: TranslationSession.Configuration?
    @Binding var status: String

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            content.translationTask(configuration) { session in
                do {
                    try await session.prepareTranslation()
                    status = "English and Italian are ready for on-device translation."
                } catch {
                    status = "Could not download languages here. On a Simulator this is expected. On an iPhone, try Settings → Apps → Translate."
                }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
