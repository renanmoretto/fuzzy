import Testing
@testable import FXCore

@Test func versionIsSet() {
    #expect(!FXCore.version.isEmpty)
}
