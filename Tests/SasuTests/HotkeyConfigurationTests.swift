import AppKit
import Carbon
import XCTest
@testable import Sasu

final class HotkeyConfigurationTests: XCTestCase {
    func testTranslationHotkeysHaveDistinctDefaults() {
        XCTAssertEqual(
            HotkeyConfiguration.defaultTranslateSelectionConfiguration,
            HotkeyConfiguration(
                keyCode: UInt32(kVK_ANSI_S),
                modifiers: UInt32(controlKey | optionKey)
            )
        )
        XCTAssertEqual(
            HotkeyConfiguration.defaultTranslateAndReplaceConfiguration,
            HotkeyConfiguration(
                keyCode: UInt32(kVK_ANSI_T),
                modifiers: UInt32(controlKey | optionKey)
            )
        )
    }

    func testDisplayNamePreservesEveryShortcutComponent() {
        let configuration = HotkeyConfiguration(
            keyCode: UInt32(kVK_Space),
            modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey)
        )

        let displayName = configuration.displayName
        for component in ["Control", "Option", "Shift", "Command", "Space"] {
            XCTAssertEqual(displayName.components(separatedBy: component).count - 1, 1)
        }
    }

    func testUnknownKeyNamePreservesNumericCode() {
        XCTAssertTrue(HotkeyConfiguration.keyName(for: 999).contains("999"))
    }

    func testEveryKeyGetsAName() {
        XCTAssertEqual(HotkeyConfiguration.keyName(for: UInt32(kVK_F5)), "F5")
        XCTAssertEqual(HotkeyConfiguration.keyName(for: UInt32(kVK_LeftArrow)), "←")
        XCTAssertEqual(HotkeyConfiguration.keyName(for: UInt32(kVK_Tab)), "⇥")

        // Letters come from the keyboard layout, so only check that one was found.
        let letterName = HotkeyConfiguration.keyName(for: UInt32(kVK_ANSI_A))
        XCTAssertFalse(letterName.isEmpty)
        XCTAssertFalse(letterName.contains("0"))
    }

    func testSymbolStringListsModifiersInSystemOrder() {
        let configuration = HotkeyConfiguration(
            keyCode: UInt32(kVK_F5),
            modifiers: UInt32(cmdKey | shiftKey | optionKey | controlKey)
        )

        XCTAssertEqual(configuration.symbolString, "⌃⌥⇧⌘F5")
    }

    func testKeyDownEventBecomesConfigurationWithoutIncidentalFlags() {
        let configuration = HotkeyConfiguration(
            keyCode: UInt16(kVK_ANSI_K),
            modifierFlags: [.command, .shift, .capsLock, .function, .numericPad]
        )

        XCTAssertEqual(
            configuration,
            HotkeyConfiguration(
                keyCode: UInt32(kVK_ANSI_K),
                modifiers: UInt32(cmdKey | shiftKey)
            )
        )
    }

    func testRecordedHotkeyNeedsCommandControlOrOption() {
        let existing = defaultConfigurations
        let bareKey = HotkeyConfiguration(keyCode: UInt32(kVK_ANSI_K), modifiers: 0)
        let shiftOnly = HotkeyConfiguration(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(shiftKey))
        let commandShift = HotkeyConfiguration(
            keyCode: UInt32(kVK_ANSI_K),
            modifiers: UInt32(cmdKey | shiftKey)
        )

        XCTAssertEqual(bareKey.changeError(for: .captureAndAsk, existing: existing), .missingModifier)
        XCTAssertEqual(shiftOnly.changeError(for: .captureAndAsk, existing: existing), .missingModifier)
        XCTAssertNil(commandShift.changeError(for: .captureAndAsk, existing: existing))
    }

    func testRecordedHotkeyCannotDuplicateAnotherAction() {
        let existing = defaultConfigurations
        let wheelHotkey = HotkeyConfiguration.defaultConfiguration

        XCTAssertEqual(
            wheelHotkey.changeError(for: .captureAndAsk, existing: existing),
            .usedByAction(wheelHotkey, .commandWheel)
        )
        // Re-recording an action's own hotkey is not a conflict with itself.
        XCTAssertNil(wheelHotkey.changeError(for: .commandWheel, existing: existing))
        // An action missing from the dictionary still counts with its default.
        XCTAssertEqual(
            wheelHotkey.changeError(for: .captureAndAsk, existing: [:]),
            .usedByAction(wheelHotkey, .commandWheel)
        )
    }

    func testCopyAndPasteCannotBecomeHotkeys() {
        let copy = HotkeyConfiguration(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey))
        let paste = HotkeyConfiguration(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey))
        let commandShiftC = HotkeyConfiguration(
            keyCode: UInt32(kVK_ANSI_C),
            modifiers: UInt32(cmdKey | shiftKey)
        )

        XCTAssertEqual(
            copy.changeError(for: .commandWheel, existing: defaultConfigurations),
            .neededForCopyAndPaste(copy)
        )
        XCTAssertEqual(
            paste.changeError(for: .commandWheel, existing: defaultConfigurations),
            .neededForCopyAndPaste(paste)
        )
        XCTAssertNil(commandShiftC.changeError(for: .commandWheel, existing: defaultConfigurations))
    }

    func testStoredHotkeyRoundTripsIncludingTheAKey() throws {
        let defaults = try makeDefaults()
        // The A key has key code 0, which used to be read back as "nothing saved".
        let hotkey = HotkeyConfiguration(
            keyCode: UInt32(kVK_ANSI_A),
            modifiers: UInt32(cmdKey | shiftKey)
        )

        for action in HotkeyAction.allCases {
            action.store(hotkey, in: defaults)
            XCTAssertEqual(action.storedConfiguration(in: defaults), hotkey)
        }
    }

    func testMissingHalvesOfAStoredHotkeyFallBackToTheDefault() throws {
        let defaults = try makeDefaults()
        let action = HotkeyAction.captureAndAsk

        XCTAssertEqual(action.storedConfiguration(in: defaults), action.defaultConfiguration)

        // Earlier versions saved the key and the modifiers separately.
        defaults.set(Int(cmdKey), forKey: action.modifiersDefaultsKey)
        XCTAssertEqual(
            action.storedConfiguration(in: defaults),
            HotkeyConfiguration(
                keyCode: action.defaultConfiguration.keyCode,
                modifiers: UInt32(cmdKey)
            )
        )

        action.removeStoredConfiguration(from: defaults)
        defaults.set(kVK_ANSI_J, forKey: action.keyCodeDefaultsKey)
        XCTAssertEqual(
            action.storedConfiguration(in: defaults),
            HotkeyConfiguration(
                keyCode: UInt32(kVK_ANSI_J),
                modifiers: action.defaultConfiguration.modifiers
            )
        )
    }

    func testHotkeyActionsKeepTheirStorageKeysAndIdentifiers() {
        XCTAssertEqual(
            HotkeyAction.allCases.map(\.keyCodeDefaultsKey),
            [
                "hotkeyKeyCode",
                "captureAndAskHotkeyKeyCode",
                "translateSelectionHotkeyKeyCode",
                "translateAndReplaceHotkeyKeyCode"
            ]
        )
        XCTAssertEqual(
            HotkeyAction.allCases.map(\.modifiersDefaultsKey),
            [
                "hotkeyModifiers",
                "captureAndAskHotkeyModifiers",
                "translateSelectionHotkeyModifiers",
                "translateAndReplaceHotkeyModifiers"
            ]
        )
        XCTAssertEqual(HotkeyAction.allCases.map(\.registrationIdentifier), [1, 2, 3, 4])
    }

    private var defaultConfigurations: [HotkeyAction: HotkeyConfiguration] {
        Dictionary(
            uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, $0.defaultConfiguration) }
        )
    }

    private func makeDefaults() throws -> UserDefaults {
        let suiteName = "HotkeyConfigurationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }
}
