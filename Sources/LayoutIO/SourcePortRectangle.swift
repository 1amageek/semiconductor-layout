import LayoutCore
import LayoutIR

/// An admitted rectangular source surface whose endpoints own its DBU geometry.
struct SourcePortRectangle {
    let minimum: IRPoint
    let maximum: IRPoint

    init?(points: [IRPoint]) {
        var vertices = points
        if vertices.first == vertices.last { vertices.removeLast() }
        guard vertices.count == 4, Set(vertices).count == 4,
              Set(vertices.map(\.x)).count == 2, Set(vertices.map(\.y)).count == 2,
              let minX = vertices.map(\.x).min(), let maxX = vertices.map(\.x).max(),
              let minY = vertices.map(\.y).min(), let maxY = vertices.map(\.y).max(),
              minX < maxX, minY < maxY,
              (Int64(minX) + Int64(maxX)) % 2 == 0,
              (Int64(minY) + Int64(maxY)) % 2 == 0 else { return nil }
        for index in vertices.indices {
            let a = vertices[index], b = vertices[(index + 1) % 4]
            guard (a.x == b.x) != (a.y == b.y) else { return nil }
        }
        minimum = .init(x: minX, y: minY)
        maximum = .init(x: maxX, y: maxY)
    }

    init(rect: LayoutRect, dbu: Double) throws {
        func origin(_ value: Double) throws -> Int32 {
            guard value.isFinite, let candidate = Int32(exactly: (value * dbu).rounded()),
                  Double(candidate) / dbu == value else {
                throw LayoutIOError.unsupportedSourcePin("Source rectangle origin is off-grid or outside Int32")
            }
            return candidate
        }
        func span(_ value: Double) throws -> Int64 {
            let raw = value * dbu
            guard raw.isFinite, raw.rounded() > 0, raw.rounded() <= Double(UInt32.max),
                  let candidate = Int64(exactly: raw.rounded()), Double(candidate) / dbu == value else {
                throw LayoutIOError.unsupportedSourcePin("Source rectangle span is nonpositive, off-grid or overflowing")
            }
            return candidate
        }
        let x1 = try origin(rect.origin.x), y1 = try origin(rect.origin.y)
        let width = try span(rect.size.width), height = try span(rect.size.height)
        guard let x2 = Int32(exactly: Int64(x1) + width),
              let y2 = Int32(exactly: Int64(y1) + height),
              (Int64(x1) + Int64(x2)) % 2 == 0,
              (Int64(y1) + Int64(y2)) % 2 == 0 else {
            throw LayoutIOError.unsupportedSourcePin("Source rectangle endpoint overflows or its center is off-grid")
        }
        minimum = .init(x: x1, y: y1)
        maximum = .init(x: x2, y: y2)
    }

    var center: IRPoint {
        .init(x: Int32((Int64(minimum.x) + Int64(maximum.x)) / 2),
              y: Int32((Int64(minimum.y) + Int64(maximum.y)) / 2))
    }

    var boundaryPoints: [IRPoint] {
        [minimum, .init(x: maximum.x, y: minimum.y), maximum,
         .init(x: minimum.x, y: maximum.y), minimum]
    }

    func layoutCenter(dbu: Double) -> LayoutPoint {
        .init(x: Double(center.x) / dbu, y: Double(center.y) / dbu)
    }

    func layoutSize(dbu: Double) -> LayoutSize {
        .init(width: Double(Int64(maximum.x) - Int64(minimum.x)) / dbu,
              height: Double(Int64(maximum.y) - Int64(minimum.y)) / dbu)
    }
}
