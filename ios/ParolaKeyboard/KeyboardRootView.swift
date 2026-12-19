import SwiftUI
import UIKit

struct KeyboardRootView: View {
    @ObservedObject var model: KeyboardModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 6) {
            translationBar
            keyRows
        }
        .padding(.horizontal, 3)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(keyboardBackground)
    }

    private var translationBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Italian")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if !model.status.isEmpty {
                    Text(model.status)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Button(action: model.insertTranslation) {
                HStack(alignment: .center, spacing: 8) {
                    Text(model.barText)
                        .font(.system(size: model.isEcho ? 16 : 18, weight: model.isEcho ? .medium : .semibold))
                        .foregroundStyle(model.isEcho ? Color.secondary : Color.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if model.canInsertSentence {
                        Image(systemName: "text.insert")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(barFill)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!model.canInsertSentence)
            .accessibilityIdentifier("translation-bar")
            .accessibilityLabel(model.canInsertSentence ? "Insert Italian: \(model.italianSentence)" : model.barText)

            HStack(spacing: 6) {
                chip(
                    title: model.italianWord.isEmpty ? "…" : model.italianWord,
                    subtitle: model.wordSource.isEmpty ? "Latest word" : model.wordSource,
                    enabled: !model.italianWord.isEmpty,
                    action: model.insertWord,
                    id: "word-chip"
                )
                chip(
                    title: model.italianPhrase.isEmpty ? "…" : model.italianPhrase,
                    subtitle: model.phraseSource.isEmpty ? "Latest phrase" : model.phraseSource,
                    enabled: !model.italianPhrase.isEmpty,
                    action: model.insertPhrase,
                    id: "phrase-chip"
                )
            }
        }
        .padding(.horizontal, 6)
    }

    private func chip(title: String, subtitle: String, enabled: Bool, action: @escaping () -> Void, id: String) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(barFill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
        .accessibilityLabel("Insert \(title)")
    }

    @ViewBuilder
    private var keyRows: some View {
        switch model.page {
        case .letters:
            letterRows
        case .numbers:
            numberRows
        case .symbols:
            symbolRows
        }
    }

    private var letterRows: some View {
        VStack(spacing: 8) {
            keyRow(["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"])
            keyRow(["A", "S", "D", "F", "G", "H", "J", "K", "L"])
                .padding(.horizontal, 16)
            HStack(spacing: 6) {
                specialKey(
                    title: model.shift == .locked ? "⇪" : "⇧",
                    id: "shift",
                    fill: model.shift == .off ? specialFill : letterFill,
                    action: model.tapShift
                )
                .frame(width: 42)
                ForEach(["Z", "X", "C", "V", "B", "N", "M"], id: \.self) { letter in
                    letterKey(letter)
                }
                BackspaceKey(action: model.tapBackspace)
                    .frame(width: 42)
            }
            bottomRow(toggleTitle: "123", toggleId: "numbers", togglePage: .numbers)
        }
    }

    private var numberRows: some View {
        VStack(spacing: 8) {
            keyRow(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"], letters: false)
            keyRow(["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""], letters: false)
            HStack(spacing: 6) {
                specialKey(title: "#+=", id: "symbols", fill: specialFill) {
                    model.page = .symbols
                }
                .frame(width: 48)
                ForEach([".", ",", "?", "!", "'"], id: \.self) { mark in
                    punctuationKey(mark)
                }
                BackspaceKey(action: model.tapBackspace)
                    .frame(width: 42)
            }
            bottomRow(toggleTitle: "ABC", toggleId: "letters", togglePage: .letters)
        }
    }

    private var symbolRows: some View {
        VStack(spacing: 8) {
            keyRow(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="], letters: false)
            keyRow(["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"], letters: false)
            HStack(spacing: 6) {
                specialKey(title: "123", id: "numbers", fill: specialFill) {
                    model.page = .numbers
                }
                .frame(width: 48)
                ForEach([".", ",", "?", "!", "'"], id: \.self) { mark in
                    punctuationKey(mark)
                }
                BackspaceKey(action: model.tapBackspace)
                    .frame(width: 42)
            }
            bottomRow(toggleTitle: "ABC", toggleId: "letters", togglePage: .letters)
        }
    }

    private func bottomRow(toggleTitle: String, toggleId: String, togglePage: KeyboardPage) -> some View {
        HStack(spacing: 6) {
            specialKey(title: toggleTitle, id: toggleId, fill: specialFill) {
                model.page = togglePage
            }
            .frame(width: 48)
            GlobeKey(model: model)
                .frame(width: 42)
            specialKey(title: "space", id: "space", fill: letterFill, action: model.tapSpace)
            specialKey(title: "return", id: "return", fill: specialFill, action: model.tapReturn)
                .frame(width: 78)
        }
    }

    private func keyRow(_ keys: [String], letters: Bool = true) -> some View {
        HStack(spacing: 6) {
            ForEach(keys, id: \.self) { key in
                if letters {
                    letterKey(key)
                } else {
                    punctuationKey(key)
                }
            }
        }
    }

    private func letterKey(_ letter: String) -> some View {
        let shown = model.shift == .off ? letter.lowercased() : letter.uppercased()
        return Button {
            model.tapLetter(letter)
        } label: {
            Text(shown)
                .font(.system(size: 22, weight: .regular))
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(letterFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.18), radius: 0, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("key-\(letter.lowercased())")
        .accessibilityLabel(shown)
    }

    private func punctuationKey(_ mark: String) -> some View {
        Button {
            model.tapPunctuation(mark)
        } label: {
            Text(mark)
                .font(.system(size: 20, weight: .regular))
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(letterFill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.18), radius: 0, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("key-\(mark)")
        .accessibilityLabel(mark)
    }

    private func specialKey(title: String, id: String, fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: title.count > 1 ? 15 : 20, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(fill)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.18), radius: 0, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(title)
    }

    private var keyboardBackground: Color {
        colorScheme == .dark ? Color(red: 0.17, green: 0.17, blue: 0.18) : Color(red: 0.82, green: 0.84, blue: 0.86)
    }

    private var letterFill: Color {
        colorScheme == .dark ? Color(red: 0.42, green: 0.42, blue: 0.44) : .white
    }

    private var specialFill: Color {
        colorScheme == .dark ? Color(red: 0.27, green: 0.27, blue: 0.29) : Color(red: 0.67, green: 0.70, blue: 0.74)
    }

    private var barFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.72)
    }
}

private struct BackspaceKey: View {
    let action: () -> Void
    @State private var timer: Timer?

    var body: some View {
        Image(systemName: "delete.left")
            .font(.system(size: 18, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if timer == nil {
                            action()
                            timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { _ in
                                action()
                            }
                        }
                    }
                    .onEnded { _ in
                        timer?.invalidate()
                        timer = nil
                    }
            )
            .accessibilityIdentifier("backspace")
            .accessibilityLabel("backspace")
            .accessibilityAddTraits(.isButton)
    }
}

private struct GlobeKey: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        GlobeButton { view, event in
            model.controller?.handleGlobe(from: view, event: event)
        }
        .accessibilityIdentifier("globe")
        .accessibilityLabel("next keyboard")
    }
}

private struct GlobeButton: UIViewRepresentable {
    var handle: (UIView, UIEvent) -> Void

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        button.tintColor = .label
        button.backgroundColor = UIColor.tertiarySystemFill
        button.layer.cornerRadius = 6
        button.accessibilityIdentifier = "globe"
        button.accessibilityLabel = "next keyboard"
        button.addTarget(context.coordinator, action: #selector(Coordinator.touch(_:event:)), for: .allTouchEvents)
        return button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {
        context.coordinator.handle = handle
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(handle: handle)
    }

    final class Coordinator: NSObject {
        var handle: (UIView, UIEvent) -> Void

        init(handle: @escaping (UIView, UIEvent) -> Void) {
            self.handle = handle
        }

        @objc func touch(_ sender: UIButton, event: UIEvent) {
            handle(sender, event)
        }
    }
}
