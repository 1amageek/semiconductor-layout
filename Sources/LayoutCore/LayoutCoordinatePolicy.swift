/// Selects whether standard output may quantize meaningful fractional DBU values.
public enum LayoutCoordinatePolicy: String, Hashable, Sendable, Codable {
    case nearest
    case exact
}
