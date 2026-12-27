import Foundation
import Testing

@testable import Searoom

@Suite struct CommandTests {
    @Test func options() {
        #expect(Command([]) == nil && Command(["--hidden"]) == nil && Command(["-psn_0_1"]) == nil)
        #expect(Command(["--scan"]) == .scan(.init()))
        #expect(
            Command(["--scan", "--json-progress", "--background"])
                == .scan(.init(isBackground: true, printsProgress: true))
        )
        #expect(
            Command(["--autostart", "on"]) == .autostart(true) && Command(["--autostart", "off"]) == .autostart(false)
        )
        #expect(Command(["--autostart"]) == .mistake && Command(["--autostart", "maybe"]) == .mistake)
    }

    @Test func progress() {
        #expect(ScanProgress(step: 1, stage: "", done: 50, of: 100).share == 0.125)
        #expect(ScanProgress(step: 3, stage: "").share == 0.5)
        // The disk can hold more folders than last time.
        #expect(ScanProgress(step: 1, stage: "", done: 300, of: 100).share == 0.25)
    }
}
