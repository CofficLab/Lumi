import Foundation

public enum DatabaseRowExporter {
    public static func csvString(columns: [String], row: [SQLiteValue]) -> String {
        ([csvEscapeHeader(columns)] + [row.map(csvField).joined(separator: ",")]).joined(separator: "\n")
    }

    public static func tsvString(row: [SQLiteValue]) -> String {
        row.map { value -> String in
            switch value {
            case .null: return "NULL"
            case .blob: return value.cellText
            default:
                return value.cellText
                    .replacingOccurrences(of: "\t", with: " ")
                    .replacingOccurrences(of: "\r\n", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
            }
        }.joined(separator: "\t")
    }

    public static func jsonString(columns: [String], row: [SQLiteValue]) -> String {
        var object: [String: Any] = [:]
        for (index, name) in columns.enumerated() {
            guard index < row.count else { break }
            object[name] = row[index].jsonCompatibleValue
        }
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private static func csvEscapeHeader(_ columns: [String]) -> String {
        columns.map { text -> String in
            if text.contains(",") || text.contains("\"") || text.contains("\n") || text.contains("\r") {
                return "\"\(text.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return text
        }.joined(separator: ",")
    }

    private static func csvField(_ value: SQLiteValue) -> String {
        switch value {
        case .null:
            return ""
        case .integer(let v):
            return String(v)
        case .real(let v):
            return v.isFinite ? String(v) : ""
        case .blob(let data):
            return "\"\(data.base64EncodedString())\""
        case .text(let text):
            if text.contains(",") || text.contains("\"") || text.contains("\n") || text.contains("\r") {
                return "\"\(text.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return text
        }
    }
}
