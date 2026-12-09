// Loads the SwiftPM test bundle and runs Swift Testing directly. Needed only with the Command Line Tools,
// whose `swift test` builds Swift Testing suites but does not run them; with Xcode, use `swift test`.
import Foundation
import Testing

let bundle = CommandLine.arguments[1]
guard dlopen(bundle, RTLD_NOW) != nil else {
    FileHandle.standardError.write("Could not load \(bundle): \(String(cString: dlerror()))\n".data(using: .utf8)!)
    exit(2)
}
await Testing.__swiftPMEntryPoint() as Never
