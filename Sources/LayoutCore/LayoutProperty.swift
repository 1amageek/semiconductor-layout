/// One ordered standard-interchange property, independently of its named projection.
public struct LayoutProperty: Hashable, Sendable, Codable {
    public var attribute: Int16
    public var value: String

    public init(attribute: Int16, value: String) {
        self.attribute = attribute
        self.value = value
    }

    private var namedValue: (String, String)? {
        let parts = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return nil }
        return (String(parts[0]), String(parts[1]))
    }

    /// Keeps the established last-value projection, including unique opaque keys.
    public static func projection(of records: [LayoutProperty]) -> [String: String] {
        associated(records).values
    }

    /// Untouched keys preserve source order and duplicates. An edited key updates
    /// every corresponding source record; removing a key removes those records.
    public static func reconciled(_ records: [LayoutProperty], with values: [String: String]) -> [LayoutProperty] {
        let source = associated(records)
        var result: [LayoutProperty] = []
        for (record, key) in zip(records, source.keys) {
            guard let value = values[key] else { continue }
            if source.values[key] == value {
                result.append(record)
            } else {
                result.append(LayoutProperty(attribute: record.attribute,
                    value: record.namedValue == nil ? value : "\(key)=\(value)"))
            }
        }
        for key in values.keys.sorted() where source.values[key] == nil {
            if let value = values[key] { result.append(.init(attribute: 0, value: "\(key)=\(value)")) }
        }
        return result
    }

    private static func associated(_ records: [LayoutProperty]) -> (values: [String: String], keys: [String]) {
        var values: [String: String] = [:]
        var keys: [String] = []
        for record in records {
            if let (key, value) = record.namedValue {
                values[key] = value
                keys.append(key)
            } else {
                let base = "property.\(record.attribute)"
                var key = base, index = 1
                while values[key] != nil { key = "\(base).\(index)"; index += 1 }
                keys.append(key)
                values[key] = record.value
            }
        }
        return (values, keys)
    }
}
