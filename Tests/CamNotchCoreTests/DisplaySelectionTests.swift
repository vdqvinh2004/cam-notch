import Testing
@testable import CamNotchCore

@Test func displaySelectionKeepsDisconnectedChoiceAndUsesFallback() {
    let selected = "display:12345678-1234-1234-1234-123456789ABC"
    #expect(DisplaySelection.isValid(selected))
    #expect(!DisplaySelection.isValid("display:not-a-uuid"))
    #expect(DisplaySelection.selectedIDs(mode: selected, available: ["main"], builtIn: []) == ["main"])
    #expect(DisplaySelection.selectedIDs(mode: selected, available: ["main", selected], builtIn: []) == [selected])
    #expect(DisplaySelection.selectedIDs(mode: "built-in", available: ["external", "internal"], builtIn: ["internal"]) == ["internal"])
    #expect(DisplaySelection.selectedIDs(mode: "all", available: ["a", "b"], builtIn: []) == ["a", "b"])
    #expect(DisplaySelection.selectedIDs(mode: "main", available: [], builtIn: []) == [])
}
