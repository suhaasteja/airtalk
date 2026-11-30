import AirTalkCore
import Foundation
import Testing

struct CaptionStoreTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 0)

    @Test func localUtteranceGetsItsOwnTranslation() {
        var store = CaptionStore()
        let a = store.addUtterance(speaker: .host, text: "Hello", now: t0)
        let b = store.addUtterance(speaker: .guest, text: "Oi", now: t0 + 1)
        store.setTranslation("Hi", for: b)
        store.setTranslation("Olá", for: a)
        #expect(store.lines.map(\.translation) == ["Olá", "Hi"])
    }
}
