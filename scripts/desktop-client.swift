import Foundation

// Keep credentials out of shell arguments. Only a desktop client may be packaged.
struct DesktopConfiguration: Codable {
    struct Client: Codable {
        let client_id: String
        let client_secret: String?
    }
    let installed: Client
}

do {
    guard CommandLine.arguments.count == 3 else { throw CocoaError(.fileReadInvalidFileName) }
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let client = try JSONDecoder().decode(DesktopConfiguration.self, from: data)
    guard client.installed.client_id.range(
        of: #"^[a-zA-Z0-9-]+\.apps\.googleusercontent\.com\z"#, options: .regularExpression
    ) != nil else { throw CocoaError(.fileReadCorruptFile) }
    try JSONEncoder().encode(client).write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
} catch {
    FileHandle.standardError.write(Data("Could not package the Google Desktop app configuration.\n".utf8))
    exit(1)
}
