import XCTest
@testable import ShelfDemo

@MainActor
final class AppleScriptStringTests: XCTestCase {
    func test_file_names_stay_data() {
        let names = [
            "plain.txt",
            #"quote".txt"#,
            #"back\slash\"#,
            #"a\" & (do shell script "echo injected") & "b"#,
            "línea ünï 日本.txt",
        ]
        for name in names {
            var error: NSDictionary?
            let result = NSAppleScript(source: "return \(AppleScriptString.literal(name))")?
                .executeAndReturnError(&error)
            XCTAssertNil(error, name)
            XCTAssertEqual(result?.stringValue, name)
        }
    }
}
