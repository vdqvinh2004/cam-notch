import Foundation
import Testing
@testable import CamNotchCore

@Test func focusSchemaDistinguishesUnknownOffAndNamedActive() {
    let off = Data(#"{"data":[{"storeAssertionRecords":[]}]}"#.utf8)
    #expect(FocusSnapshot.decode(assertions: off)?.active == false)
    #expect(FocusSnapshot.decode(assertions: Data("{}".utf8)) == nil)
    #expect(FocusSnapshot.decode(assertions: Data(#"{"data":[{}]}"#.utf8)) == nil)
    let active = Data(#"{"data":[{"storeAssertionRecords":[{"assertionStartDateTimestamp":100,"assertionDetails":{"assertionDetailsModeIdentifier":"fixture.work"}}]}]}"#.utf8)
    let modes = Data(#"{"data":[{"modeConfigurations":[{"mode":{"modeIdentifier":"fixture.work","name":"Work fixture"}}]}]}"#.utf8)
    let snapshot = FocusSnapshot.decode(assertions: active, configurations: modes)
    #expect(snapshot?.active == true)
    #expect(snapshot?.identifier == "fixture.work")
    #expect(snapshot?.name == "Work fixture")
    #expect(FocusSnapshot.decode(assertions: active)?.name == nil)
}

@Test func focusMalformedAndAmbiguousAssertionsAreUnknownNotOff() {
    let boolean = Data(#"{"data":[{"storeAssertionRecords":[{"assertionStartDateTimestamp":true,"assertionDetails":{"assertionDetailsModeIdentifier":"fixture"}}]}]}"#.utf8)
    #expect(FocusSnapshot.decode(assertions: boolean) == nil)
    let ambiguous = Data(#"{"data":[{"storeAssertionRecords":[{"assertionStartDateTimestamp":100,"assertionDetails":{"assertionDetailsModeIdentifier":"a"}},{"assertionStartDateTimestamp":100,"assertionDetails":{"assertionDetailsModeIdentifier":"b"}}]}]}"#.utf8)
    #expect(FocusSnapshot.decode(assertions: ambiguous) == nil)
    #expect(FocusSnapshot.decode(assertions: Data(repeating: 0, count: 524_289)) == nil)
}
