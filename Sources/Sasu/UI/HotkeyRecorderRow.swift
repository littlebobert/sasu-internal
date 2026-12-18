import AppKit
import Carbon
import SwiftUI

/// One hotkey in Settings: its name, a click-to-record field and a reset button.
struct HotkeyRecorderRow: View {
    let action: HotkeyAction
    var detail: LocalizedStringResource?

    @EnvironmentObject private var appModel: AppModel
    @StateObject private var recorder = HotkeyRecorder()
    @State private var errorMessage: String?

    private var configuration: HotkeyConfiguration {
        appModel.hotkeyConfiguration(for: action)
    }

    private var isDefault: Bool {
        configuration == action.defaultConfiguration
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(action.title)

                Spacer(minLength: 12)

                recorderField

                Button {
                    errorMessage = appModel.resetHotkeyToDefault(action)?.message
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .help("Reset to default")
                .accessibilityLabel(Text("Reset to default"))
                .opacity(isDefault ? 0 : 1)
                .disabled(isDefault)
                .accessibilityHidden(isDefault)
            }

            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear {
            recorder.stop()
        }
    }

    private var recorderField: some View {
        Button {
            if recorder.isRecording {
                recorder.stop()
            } else {
                startRecording()
            }
        } label: {
            Text(fieldText)
                .foregroundStyle(recorder.isRecording ? .secondary : .primary)
                .lineLimit(1)
                .frame(minWidth: 128)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            recorder.isRecording
                                ? Color.accentColor
                                : Color(nsColor: .separatorColor),
                            lineWidth: recorder.isRecording ? 2 : 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(HotkeyRecorderAnchor(recorder: recorder))
        .help("Click to record a new hotkey")
        .accessibilityLabel(Text(action.title))
        .accessibilityValue(Text(configuration.displayName))
    }

    private var fieldText: String {
        guard recorder.isRecording else { return configuration.symbolString }
        guard recorder.heldModifiers != 0 else { return String(localized: "Press hotkey…") }
        return HotkeyConfiguration.modifierSymbols(for: recorder.heldModifiers) + "…"
    }

    private func startRecording() {
        let appModel = appModel
        let action = action

        errorMessage = nil
        appModel.setHotkeyRecording(true)
        recorder.start(
            onCapture: { candidate in
                // A refused combination keeps recording so another can be tried right away.
                errorMessage = appModel.setHotkey(candidate, for: action)?.message
                return errorMessage == nil
            },
            onStop: {
                errorMessage = nil
                appModel.setHotkeyRecording(false)
            }
        )
    }
}

/// Listens for the next key combination while a recorder field is active.
@MainActor
final class HotkeyRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var heldModifiers: UInt32 = 0

    /// The view behind the field; says which window and which rectangle belong to it.
    weak var anchorView: NSView?

    private var eventMonitor: Any?
    private var resignKeyObserver: NSObjectProtocol?
    private var onCapture: ((HotkeyConfiguration) -> Bool)?
    private var onStop: (() -> Void)?

    /// `onCapture` returns true once a combination is accepted, which ends recording.
    /// `onStop` runs however recording ends.
    func start(
        onCapture: @escaping (HotkeyConfiguration) -> Bool,
        onStop: @escaping () -> Void
    ) {
        stop()

        self.onCapture = onCapture
        self.onStop = onStop
        heldModifiers = 0
        isRecording = true

        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self else { return event }
            return handle(event)
        }

        if let window = anchorView?.window {
            resignKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.stop()
                }
            }
        }
    }

    func stop() {
        guard isRecording else { return }

        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
        }
        eventMonitor = nil
        resignKeyObserver = nil
        isRecording = false
        heldModifiers = 0

        let onStop = onStop
        onCapture = nil
        self.onStop = nil
        onStop?()
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .flagsChanged:
            heldModifiers = HotkeyConfiguration.carbonModifiers(from: event.modifierFlags)
            return event

        case .keyDown:
            guard event.window === anchorView?.window else {
                stop()
                return event
            }
            guard !event.isARepeat else { return nil }

            let candidate = HotkeyConfiguration(
                keyCode: event.keyCode,
                modifierFlags: event.modifierFlags
            )
            if candidate.modifiers == 0, candidate.keyCode == UInt32(kVK_Escape) {
                stop()
            } else if onCapture?(candidate) == true {
                stop()
            }
            // Swallowed either way, so ⌘W or ⌘Q is recorded rather than carried out.
            return nil

        default:
            // A click on the field itself is left for its button, which toggles recording.
            if !isInsideAnchor(event) {
                stop()
            }
            return event
        }
    }

    private func isInsideAnchor(_ event: NSEvent) -> Bool {
        guard let anchorView, event.window === anchorView.window else { return false }
        return anchorView.convert(anchorView.bounds, to: nil).contains(event.locationInWindow)
    }
}

/// An invisible AppKit view placed behind the recorder field.
private struct HotkeyRecorderAnchor: NSViewRepresentable {
    let recorder: HotkeyRecorder

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        recorder.anchorView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        recorder.anchorView = nsView
    }
}
