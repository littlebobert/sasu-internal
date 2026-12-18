import AppKit
import Carbon
import Foundation

struct HotkeyConfiguration: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let defaultConfiguration = HotkeyConfiguration(
        keyCode: UInt32(kVK_Space),
        modifiers: UInt32(controlKey | optionKey)
    )

    static let defaultCaptureAndAskConfiguration = HotkeyConfiguration(
        keyCode: UInt32(kVK_ANSI_K),
        modifiers: UInt32(controlKey | optionKey)
    )

    static let defaultTranslateSelectionConfiguration = HotkeyConfiguration(
        keyCode: UInt32(kVK_ANSI_S),
        modifiers: UInt32(controlKey | optionKey)
    )

    static let defaultTranslateAndReplaceConfiguration = HotkeyConfiguration(
        keyCode: UInt32(kVK_ANSI_T),
        modifiers: UInt32(controlKey | optionKey)
    )

    static let legacyDefaultTranslateSelectionConfiguration =
        defaultTranslateAndReplaceConfiguration

    static let supportedModifierMask = UInt32(controlKey | optionKey | shiftKey | cmdKey)

    /// Spelled-out form for sentences, such as "Control + Option + Space".
    var displayName: String {
        let modifierNames = [
            (UInt32(controlKey), String(localized: "Control")),
            (UInt32(optionKey), String(localized: "Option")),
            (UInt32(shiftKey), String(localized: "Shift")),
            (UInt32(cmdKey), String(localized: "Command"))
        ]
            .filter { modifiers & $0.0 != 0 }
            .map { $0.1 }

        return (modifierNames + [Self.keyName(for: keyCode)]).joined(separator: " + ")
    }

    /// Compact form for the recorder field, such as "⌃⌥Space".
    var symbolString: String {
        Self.modifierSymbols(for: modifiers) + Self.keyName(for: keyCode)
    }

    /// Shift alone is not enough: Shift + K would fire while typing a capital K.
    var hasRequiredModifier: Bool {
        modifiers & UInt32(controlKey | optionKey | cmdKey) != 0
    }

    /// Sasu posts ⌘C and ⌘V itself to read and replace selections.
    var isNeededForCopyAndPaste: Bool {
        modifiers == UInt32(cmdKey)
            && (keyCode == UInt32(kVK_ANSI_C) || keyCode == UInt32(kVK_ANSI_V))
    }

    /// Why this combination cannot become the hotkey for `action`, given what every
    /// action currently uses. Returns nil when it is fine to register.
    func changeError(
        for action: HotkeyAction,
        existing: [HotkeyAction: HotkeyConfiguration]
    ) -> HotkeyChangeError? {
        guard hasRequiredModifier else { return .missingModifier }
        guard !isNeededForCopyAndPaste else { return .neededForCopyAndPaste(self) }

        let conflictingAction = HotkeyAction.allCases.first { other in
            other != action && (existing[other] ?? other.defaultConfiguration) == self
        }
        if let conflictingAction {
            return .usedByAction(self, conflictingAction)
        }
        return nil
    }

    static func modifierSymbols(for modifiers: UInt32) -> String {
        [
            (UInt32(controlKey), "⌃"),
            (UInt32(optionKey), "⌥"),
            (UInt32(shiftKey), "⇧"),
            (UInt32(cmdKey), "⌘")
        ]
            .filter { modifiers & $0.0 != 0 }
            .map { $0.1 }
            .joined()
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }

    static func keyName(for keyCode: UInt32) -> String {
        specialKeyName(for: keyCode)
            ?? layoutKeyName(for: keyCode)
            ?? String(localized: "Key \(Int(keyCode))")
    }

    private static func specialKeyName(for keyCode: UInt32) -> String? {
        switch Int(keyCode) {
        case kVK_Space: return String(localized: "Space")
        case kVK_Return: return String(localized: "Return")
        case kVK_ANSI_KeypadEnter: return "⌤"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        case kVK_JIS_Eisu: return "英数"
        case kVK_JIS_Kana: return "かな"
        default: return functionKeyNames[Int(keyCode)]
        }
    }

    private static let functionKeyNames: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"
    ]

    /// The character printed on the key in the user's keyboard layout. The ASCII-capable
    /// layout comes first so a Japanese or Chinese input method still yields "K", not kana.
    private static func layoutKeyName(for keyCode: UInt32) -> String? {
        guard keyCode <= 0x7F else { return nil }

        let inputSources = [
            TISCopyCurrentASCIICapableKeyboardLayoutInputSource(),
            TISCopyCurrentKeyboardLayoutInputSource()
        ].compactMap { $0?.takeRetainedValue() }

        for inputSource in inputSources {
            guard let rawLayoutData = TISGetInputSourceProperty(
                inputSource,
                kTISPropertyUnicodeKeyLayoutData
            ) else { continue }
            let layoutData = Unmanaged<CFData>.fromOpaque(rawLayoutData)
                .takeUnretainedValue() as Data

            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = layoutData.withUnsafeBytes { buffer -> OSStatus in
                guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                    return OSStatus(paramErr)
                }
                return UCKeyTranslate(
                    layout,
                    UInt16(keyCode),
                    UInt16(kUCKeyActionDisplay),
                    0,
                    UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask),
                    &deadKeyState,
                    characters.count,
                    &length,
                    &characters
                )
            }
            guard status == noErr, length > 0 else { continue }

            let name = String(utf16CodeUnits: characters, count: length).uppercased()
            let isPrintable = name.unicodeScalars.contains { scalar in
                !CharacterSet.whitespacesAndNewlines.contains(scalar)
                    && !CharacterSet.controlCharacters.contains(scalar)
            }
            if isPrintable {
                return name
            }
        }

        return nil
    }
}

extension HotkeyConfiguration {
    /// The combination a key-down event describes, ignoring Caps Lock, Fn and the like.
    init(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) {
        self.init(
            keyCode: UInt32(keyCode),
            modifiers: Self.carbonModifiers(from: modifierFlags)
        )
    }
}

/// The four things a global hotkey can trigger.
enum HotkeyAction: Int, CaseIterable, Identifiable {
    case commandWheel = 1
    case captureAndAsk
    case translateSelection
    case translateAndReplace

    var id: Int { rawValue }

    var registrationIdentifier: UInt32 { UInt32(rawValue) }

    var title: String {
        switch self {
        case .commandWheel: return String(localized: "Sasu Command Wheel")
        case .captureAndAsk: return String(localized: "Capture & Ask")
        case .translateSelection: return String(localized: "Translate Selection")
        case .translateAndReplace: return String(localized: "Translate & Replace")
        }
    }

    var defaultConfiguration: HotkeyConfiguration {
        switch self {
        case .commandWheel: return .defaultConfiguration
        case .captureAndAsk: return .defaultCaptureAndAskConfiguration
        case .translateSelection: return .defaultTranslateSelectionConfiguration
        case .translateAndReplace: return .defaultTranslateAndReplaceConfiguration
        }
    }

    var keyCodeDefaultsKey: String {
        switch self {
        case .commandWheel: return "hotkeyKeyCode"
        case .captureAndAsk: return "captureAndAskHotkeyKeyCode"
        case .translateSelection: return "translateSelectionHotkeyKeyCode"
        case .translateAndReplace: return "translateAndReplaceHotkeyKeyCode"
        }
    }

    var modifiersDefaultsKey: String {
        switch self {
        case .commandWheel: return "hotkeyModifiers"
        case .captureAndAsk: return "captureAndAskHotkeyModifiers"
        case .translateSelection: return "translateSelectionHotkeyModifiers"
        case .translateAndReplace: return "translateAndReplaceHotkeyModifiers"
        }
    }

    /// The saved hotkey, falling back to the default for whichever half was never saved.
    func storedConfiguration(in defaults: UserDefaults) -> HotkeyConfiguration {
        let fallback = defaultConfiguration

        // Key code 0 is the A key, so "nothing saved" is told apart by presence, not by value.
        let keyCode = (defaults.object(forKey: keyCodeDefaultsKey) as? NSNumber)
            .flatMap { UInt32(exactly: $0.intValue) }
            ?? fallback.keyCode
        let savedModifiers = (UInt32(exactly: defaults.integer(forKey: modifiersDefaultsKey)) ?? 0)
            & HotkeyConfiguration.supportedModifierMask

        return HotkeyConfiguration(
            keyCode: keyCode,
            modifiers: savedModifiers == 0 ? fallback.modifiers : savedModifiers
        )
    }

    func store(_ configuration: HotkeyConfiguration, in defaults: UserDefaults) {
        defaults.set(Int(configuration.keyCode), forKey: keyCodeDefaultsKey)
        defaults.set(Int(configuration.modifiers), forKey: modifiersDefaultsKey)
    }

    func removeStoredConfiguration(from defaults: UserDefaults) {
        defaults.removeObject(forKey: keyCodeDefaultsKey)
        defaults.removeObject(forKey: modifiersDefaultsKey)
    }
}

/// Why a hotkey change was refused. The previous hotkey stays in place.
enum HotkeyChangeError: Error, Equatable {
    case missingModifier
    case neededForCopyAndPaste(HotkeyConfiguration)
    case usedByAction(HotkeyConfiguration, HotkeyAction)
    case registrationFailed(HotkeyConfiguration)

    var message: String {
        switch self {
        case .missingModifier:
            return String(localized: "Include ⌘, ⌃ or ⌥ in the hotkey.")
        case .neededForCopyAndPaste(let configuration):
            return String(localized: "Sasu needs \(configuration.symbolString) for copy and paste. Try another hotkey.")
        case .usedByAction(let configuration, let action):
            return String(localized: "\(configuration.symbolString) is already used for \(action.title).")
        case .registrationFailed(let configuration):
            return String(localized: "macOS would not register \(configuration.symbolString). Try another hotkey.")
        }
    }
}
