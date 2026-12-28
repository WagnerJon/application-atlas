import Foundation

@main struct MCPImportTests {
    @MainActor static func main() {
        let path = CommandLine.arguments[1]
        let store = ApplicationStore(directory: URL(fileURLWithPath: path))
        store.importAssistantRecords()
        store.importAssistantRecords()
        precondition(store.applications.count == 1)
        let application = store.applications[0]
        precondition(application.organization == "Example University" && application.status == .interview)
        precondition(application.kind == .phd && application.sentDate != nil)
    }
}
