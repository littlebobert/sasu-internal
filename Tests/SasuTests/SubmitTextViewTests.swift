import AppKit
import XCTest
@testable import Sasu

@MainActor
final class SubmitTextViewTests: XCTestCase {
    private func returnKey() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        )!
    }

    func testReturnSendsWhenNothingIsBeingComposed() {
        let textView = SubmitTextView()
        textView.string = "こんにちは"
        var sent = 0
        textView.onSubmit = { sent += 1 }

        textView.keyDown(with: returnKey())

        XCTAssertEqual(sent, 1)
    }

    func testReturnDoesNotSendWhileAnInputMethodIsComposing() {
        let textView = SubmitTextView()
        var sent = 0
        textView.onSubmit = { sent += 1 }
        textView.setMarkedText(
            "にほんご",
            selectedRange: NSRange(location: 4, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertTrue(textView.hasMarkedText())

        textView.keyDown(with: returnKey())

        XCTAssertEqual(sent, 0)
    }
}
