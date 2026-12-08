import Testing

@testable import VHSpacesCore

@Suite struct WindowKindTests {
    @Test func standardWindowWithButtonsIsTiled() {
        #expect(WindowKind(subrole: "AXStandardWindow", hasTitleBarButtons: true) == .standard)
    }

    @Test func standardWindowWithoutButtonsIsAPanel() {
        // TextEdit's Open panel: a standard window with no close, minimize or zoom button.
        #expect(WindowKind(subrole: "AXStandardWindow", hasTitleBarButtons: false) == .dialog)
    }

    @Test(arguments: ["AXDialog", "AXSystemDialog"])
    func dialogs(subrole: String) {
        #expect(WindowKind(subrole: subrole, hasTitleBarButtons: true) == .dialog)
        #expect(WindowKind(subrole: subrole, hasTitleBarButtons: false) == .dialog)
    }

    @Test(arguments: ["AXFloatingWindow", "AXSystemFloatingWindow"])
    func floatingWindows(subrole: String) {
        #expect(WindowKind(subrole: subrole, hasTitleBarButtons: true) == .floating)
    }

    @Test(arguments: [nil, "AXUnknown", "AXSheet"] as [String?])
    func others(subrole: String?) {
        #expect(WindowKind(subrole: subrole, hasTitleBarButtons: true) == .other)
    }
}
