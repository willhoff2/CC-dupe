import Foundation

/// Edits one value in a game's settings file and leaves every other line as it was.
public enum SettingsFile {
    /// `section` is nil for Options.ini, which has none.
    public static func setting(_ key: String, to value: String, section: String?,
                               separator: String, in text: String) -> String {
        var lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        // A file copied from Windows ends its lines with \r\n; splitting leaves the \r.
        let lineEnd = lines.first?.hasSuffix("\r") == true ? "\r" : ""
        let newLine = key + separator + value + lineEnd

        var sectionStart = 0
        if let section {
            guard let header = lines.firstIndex(where: { isHeader($0, named: section) }) else {
                return (lines + ["[\(section)]" + lineEnd, newLine, ""]).joined(separator: "\n")
            }
            sectionStart = header + 1
        }
        let sectionEnd = lines[sectionStart...].firstIndex(where: isAnyHeader) ?? lines.endIndex
        if let existing = lines[sectionStart..<sectionEnd].firstIndex(where: {
            self.key(of: $0)?.lowercased() == key.lowercased()
        }) {
            lines[existing] = newLine
        } else {
            lines.insert(newLine, at: section == nil ? sectionEnd : sectionStart)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func value(of key: String, in text: String) -> String? {
        for line in text.components(separatedBy: .newlines)
        where self.key(of: line)?.lowercased() == key.lowercased() {
            return line.split(separator: "=", maxSplits: 1).last?
                .trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func key(of line: String) -> String? {
        guard let equals = line.firstIndex(of: "=") else { return nil }
        return line[..<equals].trimmingCharacters(in: .whitespaces)
    }

    private static func isAnyHeader(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("[")
    }

    private static func isHeader(_ line: String, named section: String) -> Bool {
        line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "[\(section)]".lowercased()
    }
}
