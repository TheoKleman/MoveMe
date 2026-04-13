import AppKit

enum FinderBridge {

    /// Gets the currently selected files in Finder via AppleScript.
    /// Returns an empty array if Finder has no selection or if permission is denied.
    static func selectedFiles() -> [URL] {
        let script = """
        tell application "Finder"
            set theSelection to selection
            set thePaths to {}
            repeat with anItem in theSelection
                set end of thePaths to POSIX path of (anItem as alias)
            end repeat
            return thePaths
        end tell
        """

        guard let appleScript = NSAppleScript(source: script) else { return [] }

        var errorInfo: NSDictionary?
        let result = appleScript.executeAndReturnError(&errorInfo)

        if errorInfo != nil {
            return []
        }

        // Parse the NSAppleEventDescriptor list
        var urls: [URL] = []
        let count = result.numberOfItems

        if count == 0 {
            // Single item or no items
            if let path = result.stringValue, !path.isEmpty {
                urls.append(URL(fileURLWithPath: path))
            }
        } else {
            // Multiple items — descriptors are 1-indexed
            for i in 1...count {
                if let item = result.atIndex(i), let path = item.stringValue {
                    urls.append(URL(fileURLWithPath: path))
                }
            }
        }

        return urls
    }
}
