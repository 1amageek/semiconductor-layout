import Foundation
import CryptoKit
import CircuiteFoundation
import LayoutCore
import LayoutTech
import LayoutIR
import DEF

/// Converts between IRLibrary (GDSII/OASIS intermediate representation)
/// and LayoutDocument (editor-native model).
public struct IRLayoutConverter: Sendable {
    private static let viaDefinitionPropertyAttribute: Int16 = 7301
    private static let viaDefinitionPropertyName = "lsi.viaDefinition"
    private static let defComponentNamePropertyName = "def.component.name"
    private static let defNetCountPropertyName = "def.net.count"
    private static let defNetPropertyPrefix = "def.net"
    private static let defSpecialNetCountPropertyName = "def.specialNet.count"
    private static let defSpecialNetPropertyPrefix = "def.specialNet"
    private static let defRouteKindPropertyName = "def.route.kind"
    private static let defRouteNetNamePropertyName = "def.route.netName"
    private static let defRouteStatusPropertyName = "def.route.status"
    private static let defRouteLayerNamePropertyName = "def.route.layerName"
    private static let defRouteWidthPropertyName = "def.route.width"
    private static let defRouteViaNamePropertyName = "def.route.viaName"
    private static let defRouteSpecialPointsPropertyName = "def.route.specialPoints"

    public init() {}

    // MARK: - Import: IRLibrary → LayoutDocument

    public func checkedImportLibrary(_ library: IRLibrary, tech: LayoutTechDatabase) throws -> LayoutDocument {
        let scale = library.databaseUnitScale
        let dbu = scale.databaseUnitsPerMicrometer
        let layerMap = buildLayerMap(tech: tech)
        try validateUniqueCellNames(in: library)
        let cellNameToID = buildCellNameMap(for: library)
        try validateImportLibrary(library, layerMap: layerMap, cellNameToID: cellNameToID)

        var cells: [LayoutCell] = []
        for irCell in library.cells {
            guard let cellID = cellNameToID[irCell.name] else {
                throw LayoutIOError.conversionFailed("Missing cell identifier for imported cell '\(irCell.name)'")
            }
            let cell = try convertCell(irCell, cellID: cellID, dbu: dbu, layerMap: layerMap, cellNameToID: cellNameToID)
            cells.append(cell)
        }

        return makeDocument(name: library.name, scale: scale, cells: cells, metadata: library.metadata)
    }

    private func buildCellNameMap(for library: IRLibrary) -> [String: UUID] {
        var cellNameToID: [String: UUID] = [:]
        for irCell in library.cells {
            cellNameToID[irCell.name] = stableUUID(namespace: "cell", payload: "\(library.name)|\(irCell.name)")
        }
        return cellNameToID
    }

    private func makeDocument(name: String, scale: DatabaseUnitScale, cells: [LayoutCell], metadata: [String: String]) -> LayoutDocument {
        // GDS carries no explicit top cell; the top is the cell that no
        // other cell references. Multiple roots resolve to the first in
        // library order, deterministically.
        let referencedCellIDs = Set(cells.flatMap { $0.instances.map(\.cellID) })
        let topCellID = cells.first { !referencedCellIDs.contains($0.id) }?.id ?? cells.first?.id
        return LayoutDocument(
            name: name,
            units: LayoutUnits(scale: scale),
            cells: cells,
            topCellID: topCellID,
            metadata: metadata, coordinatePolicy: .exact
        )
    }

    // MARK: - Export: LayoutDocument → IRLibrary

    public func exportLibrary(
        _ document: LayoutDocument,
        tech: LayoutTechDatabase,
        includeDEFRouteMetadata: Bool = false
    ) throws -> IRLibrary {
        let scale = document.units.scale
        let dbu = scale.databaseUnitsPerMicrometer
        let reverseLayerMap = try buildReverseLayerMap(tech: tech)
        if document.coordinatePolicy == .exact { try validateExactGrid(document, tech: tech, dbu: dbu) }

        // Build cell UUID → name mapping
        var cellIDToName: [UUID: String] = [:]
        for cell in document.cells {
            cellIDToName[cell.id] = cell.name
        }

        var irCells: [IRCell] = []
        for cell in document.cells {
            try validateUniqueCellName(cell, in: cellIDToName)
            let irCell = try convertToIRCell(
                cell,
                dbu: dbu,
                reverseLayerMap: reverseLayerMap,
                cellIDToName: cellIDToName,
                includeDEFRouteMetadata: includeDEFRouteMetadata
            )
            irCells.append(irCell)
        }

        return IRLibrary(
            name: document.name,
            databaseUnitScale: scale,
            cells: irCells, metadata: document.metadata
        )
    }

    // MARK: - Private: Import helpers

    private func validateUniqueCellNames(in library: IRLibrary) throws {
        var seen: Set<String> = []
        for cell in library.cells {
            guard seen.insert(cell.name).inserted else {
                throw LayoutIOError.conversionFailed("Duplicate imported cell name '\(cell.name)'")
            }
        }
    }

    private func validateImportLibrary(
        _ library: IRLibrary,
        layerMap: LayerMap,
        cellNameToID: [String: UUID]
    ) throws {
        for cell in library.cells {
            for element in cell.elements {
                switch element {
                case .boundary(let boundary):
                    try requireMappedLayer(
                        gdsLayer: Int(boundary.layer),
                        gdsDatatype: Int(boundary.datatype),
                        layerMap: layerMap.ids,
                        context: "boundary in cell '\(cell.name)'"
                    )
                    var points = boundary.points
                    if points.count > 1 && points.first == points.last {
                        points.removeLast()
                    }
                    guard points.count >= 3 else {
                        throw LayoutIOError.conversionFailed("Boundary in cell '\(cell.name)' has fewer than 3 points")
                    }
                case .path(let path):
                    try requireMappedRouteLayer(path, layerMap: layerMap, context: "path in cell '\(cell.name)'")
                    guard path.points.count >= 2, path.width > 0 else {
                        throw LayoutIOError.conversionFailed("Path in cell '\(cell.name)' has invalid geometry")
                    }
                    if path.pathType == .customExtension {
                        guard let begin = path.beginExtension, let end = path.endExtension,
                              (Double(begin) / library.databaseUnitScale.databaseUnitsPerMicrometer).isFinite,
                              (Double(end) / library.databaseUnitScale.databaseUnitsPerMicrometer).isFinite else {
                            throw LayoutIOError.conversionFailed("Custom path requires both endpoint extensions")
                        }
                    } else if path.beginExtension != nil || path.endExtension != nil {
                        throw LayoutIOError.conversionFailed("Non-custom path carries ignored endpoint extensions")
                    }
                    try validateRouteViaReferences(
                        path,
                        layerMap: layerMap,
                        context: "path in cell '\(cell.name)'"
                    )
                case .via(let via):
                    try validateTypedVia(via, tech: layerMap.tech, context: "via in cell '\(cell.name)'")
                case .text(let text):
                    guard text.transform.angle.isFinite, text.transform.magnification.isFinite,
                          text.transform.magnification > 0 else {
                        throw LayoutIOError.conversionFailed("Invalid imported TEXT pose")
                    }
                    try requireMappedLayer(
                        gdsLayer: Int(text.layer),
                        gdsDatatype: Int(text.texttype),
                        layerMap: layerMap.textIDs,
                        context: "text in cell '\(cell.name)'"
                    )
                case .cellRef(let reference):
                    guard cellNameToID[reference.cellName] != nil else {
                        throw LayoutIOError.conversionFailed(
                            "Cell reference '\(reference.cellName)' in cell '\(cell.name)' has no target cell"
                        )
                    }
                case .arrayRef(let reference):
                    guard cellNameToID[reference.cellName] != nil else {
                        throw LayoutIOError.conversionFailed(
                            "Array reference '\(reference.cellName)' in cell '\(cell.name)' has no target cell"
                        )
                    }
                    guard reference.columns > 0, reference.rows > 0, reference.referencePoints.count >= 3 else {
                        throw LayoutIOError.conversionFailed(
                            "Array reference '\(reference.cellName)' in cell '\(cell.name)' has invalid array geometry"
                        )
                    }
                }
            }
        }
    }

    private func validateTypedVia(_ via: IRVia, tech: LayoutTechDatabase, context: String) throws {
        guard !via.viaName.isEmpty else {
            throw LayoutIOError.conversionFailed("Blank named via master for \(context)")
        }
        let masterCount = tech.vias.filter { $0.id == via.viaName }.count
            + tech.contacts.filter { $0.id == via.viaName }.count
        guard masterCount == 1, let definition = tech.viaDefinition(for: via.viaName) else {
            throw LayoutIOError.conversionFailed("Named via '\(via.viaName)' for \(context) requires exactly one technology master (found \(masterCount))")
        }
        guard via.transform.angle.isFinite,
              via.transform.angle.truncatingRemainder(dividingBy: 90) == 0,
              via.transform.magnification == 1 else {
            throw LayoutIOError.conversionFailed("Named via '\(via.viaName)' for \(context) requires a finite orthogonal unit transform")
        }
        for key in [Self.defRouteNetNamePropertyName, Self.defRouteLayerNamePropertyName,
                    Self.defRouteKindPropertyName, Self.defRouteStatusPropertyName,
                    Self.defRouteWidthPropertyName, "def.route.shape"] {
            guard via.properties.filter({ propertyValue($0.value, for: key) != nil }).count <= 1 else {
                throw LayoutIOError.conversionFailed("Named via '\(via.viaName)' for \(context) has ambiguous route property '\(key)'")
            }
        }
        let properties = layoutProperties(from: via.properties)
        if let netName = properties[Self.defRouteNetNamePropertyName],
           netName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw LayoutIOError.conversionFailed("Named via '\(via.viaName)' for \(context) declares a blank net")
        }
        let routeLayers = tech.layers.filter { layer in
            guard layer.gdsLayer == Int(via.routeLayer),
                  layer.id == definition.bottomLayer || layer.id == definition.topLayer else { return false }
            guard let name = properties[Self.defRouteLayerNamePropertyName] else { return true }
            // DEF's explicit layer-number mapping admits case-insensitive ID/display aliases.
            return layer.id.name.caseInsensitiveCompare(name) == .orderedSame
                || layer.displayName.caseInsensitiveCompare(name) == .orderedSame
        }
        guard routeLayers.count == 1 else {
            throw LayoutIOError.conversionFailed("Named via '\(via.viaName)' for \(context) has an unresolved or conflicting route layer")
        }
        for layer in [definition.bottomLayer, definition.cutLayer, definition.topLayer] {
            guard tech.layers.filter({ $0.id == layer }).count == 1 else {
                throw LayoutIOError.conversionFailed("Named via '\(via.viaName)' for \(context) has an unknown or ambiguous master layer '\(layer.name)'")
            }
        }
    }

    private func requireMappedRouteLayer(_ path: IRPath, layerMap: LayerMap, context: String) throws {
        let properties = layoutProperties(from: path.properties)
        if let layerName = properties[Self.defRouteLayerNamePropertyName] {
            guard layerMap.idsByDEFName[normalizedDEFName(layerName)] != nil else {
                throw LayoutIOError.conversionFailed(
                    "Unmapped DEF route layer '\(layerName)' for \(context)"
                )
            }
            return
        }
        try requireMappedLayer(
            gdsLayer: Int(path.layer),
            gdsDatatype: Int(path.datatype),
            layerMap: layerMap.ids,
            context: context
        )
    }

    private func requireMappedLayer(
        gdsLayer: Int,
        gdsDatatype: Int,
        layerMap: [LayerKey: LayoutLayerID],
        context: String
    ) throws {
        guard layerMap[LayerKey(gdsLayer: gdsLayer, gdsDatatype: gdsDatatype)] != nil else {
            throw LayoutIOError.conversionFailed(
                "Unmapped GDS layer/datatype (\(gdsLayer),\(gdsDatatype)) for \(context)"
            )
        }
    }

    private func validateRouteViaReferences(_ path: IRPath, layerMap: LayerMap, context: String) throws {
        let properties = layoutProperties(from: path.properties)
        if let viaName = properties[Self.defRouteViaNamePropertyName] {
            try requireRouteViaDefinition(viaName, layerMap: layerMap, context: context)
            guard !path.points.isEmpty else {
                throw LayoutIOError.conversionFailed("DEF route via '\(viaName)' for \(context) has no placement point")
            }
        }

        guard properties[Self.defRouteKindPropertyName] == "specialNet",
              let encodedPoints = properties[Self.defRouteSpecialPointsPropertyName] else {
            return
        }

        var previousPoint: IRPoint?
        for point in decodeSpecialRoutePoints(encodedPoints) {
            if let viaName = point.viaName {
                try requireRouteViaDefinition(viaName, layerMap: layerMap, context: context)
                guard previousPoint != nil else {
                    throw LayoutIOError.conversionFailed(
                        "DEF special route via '\(viaName)' for \(context) has no preceding placement point"
                    )
                }
                continue
            }
            previousPoint = point.resolved(previous: previousPoint)
        }
    }

    private func requireRouteViaDefinition(_ viaName: String, layerMap: LayerMap, context: String) throws {
        let trimmedViaName = viaName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedViaName.isEmpty else {
            throw LayoutIOError.conversionFailed("Blank DEF route via name for \(context)")
        }
        guard layerMap.tech.viaDefinition(for: trimmedViaName) != nil else {
            throw LayoutIOError.conversionFailed(
                "DEF route via '\(trimmedViaName)' for \(context) has no technology via definition"
            )
        }
    }

    private func convertCell(
        _ irCell: IRCell,
        cellID: UUID,
        dbu: Double,
        layerMap: LayerMap,
        cellNameToID: [String: UUID]
    ) throws -> LayoutCell {
        var shapes: [LayoutShape] = []
        var vias: [LayoutVia] = []
        var labels: [LayoutLabel] = []
        var instances: [LayoutInstance] = []
        let cellProperties = layoutProperties(from: irCell.properties)
        let nets = layoutNets(from: cellProperties, elements: irCell.elements)
        let netIDByName = Dictionary(uniqueKeysWithValues: nets.map { ($0.name, $0.id) })

        for (elementIndex, element) in irCell.elements.enumerated() {
            switch element {
            case .boundary(let b):
                if let via = convertViaBoundary(b, dbu: dbu, layerMap: layerMap, netIDByName: netIDByName) {
                    vias.append(via)
                } else if let shape = convertBoundary(
                    b,
                    id: stableUUID(namespace: "boundary", payload: "\(irCell.name)|\(elementIndex)"),
                    dbu: dbu,
                    layerMap: layerMap,
                    netIDByName: netIDByName
                ) {
                    shapes.append(shape)
                }
            case .path(let p):
                if let shape = convertPath(
                    p,
                    id: stableUUID(namespace: "path", payload: "\(irCell.name)|\(elementIndex)"),
                    dbu: dbu,
                    layerMap: layerMap,
                    netIDByName: netIDByName
                ) {
                    shapes.append(shape)
                }
                vias.append(contentsOf: convertRouteVias(
                    p,
                    dbu: dbu,
                    layerMap: layerMap,
                    netIDByName: netIDByName
                ))
            case .via(let via):
                let properties = layoutProperties(from: via.properties)
                let transform = LayoutTransform(rotationDegrees: via.transform.angle,
                    magnification: via.transform.magnification, mirrorY: via.transform.mirrorX)
                vias.append(LayoutVia(
                    id: stableUUID(namespace: "typed-via", payload: "\(irCell.name)|\(elementIndex)"),
                    viaDefinitionID: via.viaName,
                    position: dbuToMicron(via.origin, dbu: dbu),
                    netID: routeNetID(from: properties, netIDByName: netIDByName),
                    geometryTransforms: via.transform == .identity ? [] : [transform],
                    properties: properties, sourceProperties: sourceProperties(via.properties)
                ))
            case .text(let t):
                if propertyValue(t.properties, for: "def.pin.id") != nil { continue }
                if let label = convertText(
                    t,
                    dbu: dbu,
                    layerMap: layerMap.textIDs,
                    netIDByName: netIDByName
                ) {
                    labels.append(label)
                }
            case .cellRef(let r):
                if let inst = convertCellRef(
                    r,
                    id: stableUUID(namespace: "cell-ref", payload: "\(irCell.name)|\(elementIndex)"),
                    dbu: dbu,
                    cellNameToID: cellNameToID
                ) {
                    instances.append(inst)
                }
            case .arrayRef(let a):
                if let inst = convertArrayRef(
                    a,
                    id: stableUUID(namespace: "array-ref", payload: "\(irCell.name)|\(elementIndex)"),
                    dbu: dbu,
                    cellNameToID: cellNameToID
                ) {
                    instances.append(inst)
                }
            }
        }

        return LayoutCell(
            id: cellID,
            name: irCell.name,
            shapes: shapes,
            vias: vias,
            labels: labels,
            pins: try importedSourceBoundPorts(irCell, dbu: dbu, layerMap: layerMap, netIDByName: netIDByName),
            instances: instances,
            nets: nets,
            properties: cellProperties, sourceProperties: sourceProperties(irCell.properties)
        )
    }

    private func convertBoundary(
        _ b: IRBoundary,
        id: UUID,
        dbu: Double,
        layerMap: LayerMap,
        netIDByName: [String: UUID]
    ) -> LayoutShape? {
        let properties = layoutProperties(from: b.properties)
        let layerID = resolveLayer(
            gdsLayer: Int(b.layer),
            gdsDatatype: Int(b.datatype),
            layerMap: layerMap.ids
        )
        // Remove closing point (GDSII requires first == last, LayoutPolygon does not)
        var pts = b.points.map { dbuToMicron($0, dbu: dbu) }
        if pts.count > 1 && pts.first == pts.last {
            pts.removeLast()
        }
        guard pts.count >= 3 else { return nil }
        return LayoutShape(
            id: id,
            layer: layerID,
            netID: routeNetID(from: properties, netIDByName: netIDByName),
            geometry: .polygon(LayoutPolygon(points: pts)),
            properties: properties, sourceProperties: sourceProperties(b.properties)
        )
    }

    private func convertPath(
        _ p: IRPath,
        id: UUID,
        dbu: Double,
        layerMap: LayerMap,
        netIDByName: [String: UUID]
    ) -> LayoutShape? {
        let properties = layoutProperties(from: p.properties)
        let layerID = routeLayerID(
            properties: properties,
            gdsLayer: Int(p.layer),
            gdsDatatype: Int(p.datatype),
            layerMap: layerMap
        )
        let pts = p.points.map { dbuToMicron($0, dbu: dbu) }
        let width = routePathWidth(
            rawWidth: Double(p.width) / dbu,
            properties: properties,
            layerID: layerID,
            tech: layerMap.tech
        )
        guard pts.count >= 2 && width > 0 else { return nil }
        let endCap: LayoutPathEndCap
        switch p.pathType {
        case .flush: endCap = .truncate
        case .round: endCap = .round
        case .halfWidthExtend: endCap = .extend
        case .customExtension:
            guard let begin = p.beginExtension, let end = p.endExtension else { return nil }
            endCap = .custom(begin: Double(begin) / dbu, end: Double(end) / dbu)
        }
        return LayoutShape(
            id: id,
            layer: layerID,
            netID: routeNetID(from: properties, netIDByName: netIDByName),
            geometry: .path(LayoutPath(points: pts, width: width, endCap: endCap)),
            properties: properties, sourceProperties: sourceProperties(p.properties)
        )
    }

    func stableUUID(namespace: String, payload: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("lsi.ir-layout|\(namespace)|\(payload)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private func routePathWidth(
        rawWidth: Double,
        properties: [String: String],
        layerID: LayoutLayerID,
        tech: LayoutTechDatabase
    ) -> Double {
        guard properties[Self.defRouteKindPropertyName] == "net",
              properties[Self.defRouteWidthPropertyName] == nil,
              let minimumWidth = tech.ruleSet(for: layerID)?.minWidth else {
            return rawWidth
        }
        return max(rawWidth, minimumWidth)
    }

    private func convertRouteVias(
        _ path: IRPath,
        dbu: Double,
        layerMap: LayerMap,
        netIDByName: [String: UUID]
    ) -> [LayoutVia] {
        let properties = layoutProperties(from: path.properties)
        guard let netID = routeNetID(from: properties, netIDByName: netIDByName) else {
            return []
        }
        if let viaName = properties[Self.defRouteViaNamePropertyName],
           let via = routeVia(
            named: viaName,
            at: path.points.last,
            dbu: dbu,
            layerMap: layerMap,
            netID: netID
           ) {
            return [via]
        }
        guard properties[Self.defRouteKindPropertyName] == "specialNet",
              let encodedPoints = properties[Self.defRouteSpecialPointsPropertyName] else {
            return []
        }
        var result: [LayoutVia] = []
        var previousPoint: IRPoint?
        for point in decodeSpecialRoutePoints(encodedPoints) {
            if let viaName = point.viaName {
                if let via = routeVia(
                    named: viaName,
                    at: previousPoint,
                    dbu: dbu,
                    layerMap: layerMap,
                    netID: netID
                ) {
                    result.append(via)
                }
                continue
            }
            let resolved = point.resolved(previous: previousPoint)
            previousPoint = resolved
        }
        return result
    }

    private func routeVia(
        named viaName: String,
        at point: IRPoint?,
        dbu: Double,
        layerMap: LayerMap,
        netID: UUID
    ) -> LayoutVia? {
        guard let point,
              layerMap.tech.viaDefinition(for: viaName) != nil else {
            return nil
        }
        return LayoutVia(
            viaDefinitionID: viaName,
            position: dbuToMicron(point, dbu: dbu),
            netID: netID
        )
    }

    private func convertText(
        _ t: IRText,
        dbu: Double,
        layerMap: [LayerKey: LayoutLayerID],
        netIDByName: [String: UUID]
    ) -> LayoutLabel? {
        let layerID = resolveLayer(gdsLayer: Int(t.layer), gdsDatatype: Int(t.texttype), layerMap: layerMap)
        let pos = dbuToMicron(t.position, dbu: dbu)
        return LayoutLabel(
            text: t.string,
            position: pos,
            layer: layerID,
            netID: propertyValue(t.properties, for: "def.pin.netName").flatMap { netIDByName[$0] },
            transform: LayoutTransform(rotationDegrees: t.transform.angle,
                magnification: t.transform.magnification, mirrorY: t.transform.mirrorX),
            properties: layoutProperties(from: t.properties), sourceProperties: sourceProperties(t.properties)
        )
    }

    private func convertCellRef(
        _ r: IRCellRef,
        id: UUID,
        dbu: Double,
        cellNameToID: [String: UUID]
    ) -> LayoutInstance? {
        guard let cellID = cellNameToID[r.cellName] else { return nil }
        let origin = dbuToMicron(r.origin, dbu: dbu)
        let transform = LayoutTransform(
            translation: origin,
            rotationDegrees: r.transform.angle,
            magnification: r.transform.magnification,
            mirrorY: r.transform.mirrorX
        )
        let instanceName = propertyValue(r.properties, for: Self.defComponentNamePropertyName) ?? r.cellName
        var result = LayoutInstance(id: id, cellID: cellID, name: instanceName, transform: transform,
            sourceProperties: sourceProperties(r.properties))
        result.properties = layoutProperties(from: r.properties)
        return result
    }

    private func convertArrayRef(
        _ a: IRArrayRef,
        id: UUID,
        dbu: Double,
        cellNameToID: [String: UUID]
    ) -> LayoutInstance? {
        guard let cellID = cellNameToID[a.cellName] else { return nil }
        guard a.referencePoints.count >= 3 else { return nil }
        let cols = Int(a.columns)
        let rows = Int(a.rows)
        guard cols > 0, rows > 0 else { return nil }

        let origin = a.referencePoints[0]
        let colEnd = a.referencePoints[1]
        let rowEnd = a.referencePoints[2]

        let colDX = Double(Int64(colEnd.x) - Int64(origin.x)) / Double(cols)
        let colDY = Double(Int64(colEnd.y) - Int64(origin.y)) / Double(cols)
        let rowDX = Double(Int64(rowEnd.x) - Int64(origin.x)) / Double(rows)
        let rowDY = Double(Int64(rowEnd.y) - Int64(origin.y)) / Double(rows)

        let transform = LayoutTransform(
            translation: dbuToMicron(origin, dbu: dbu),
            rotationDegrees: a.transform.angle,
            magnification: a.transform.magnification,
            mirrorY: a.transform.mirrorX
        )
        var result = LayoutInstance(
            id: id,
            cellID: cellID,
            name: propertyValue(a.properties, for: Self.defComponentNamePropertyName) ?? a.cellName,
            transform: transform,
            repetition: LayoutRepetition(
                columns: cols,
                rows: rows,
                columnStep: LayoutPoint(x: colDX / dbu, y: colDY / dbu),
                rowStep: LayoutPoint(x: rowDX / dbu, y: rowDY / dbu)
            ), sourceProperties: sourceProperties(a.properties)
        )
        result.properties = layoutProperties(from: a.properties)
        return result
    }

    private func convertViaBoundary(_ boundary: IRBoundary, dbu: Double, layerMap: LayerMap, netIDByName: [String: UUID]) -> LayoutVia? {
        guard let viaDefinitionID = viaDefinitionID(from: boundary.properties) else {
            return nil
        }
        guard let definition = layerMap.tech.viaDefinition(for: viaDefinitionID) else {
            return nil
        }
        guard layerMap.ids[LayerKey(gdsLayer: Int(boundary.layer), gdsDatatype: Int(boundary.datatype))] == definition.cutLayer else {
            return nil
        }
        guard let rect = rectangle(from: boundary.points, dbu: dbu) else {
            return nil
        }
        guard approximatelyEqual(rect.size.width, definition.cutSize.width, tolerance: 1 / dbu),
              approximatelyEqual(rect.size.height, definition.cutSize.height, tolerance: 1 / dbu) else {
            return nil
        }
        let properties = layoutProperties(from: boundary.properties)
        return LayoutVia(viaDefinitionID: viaDefinitionID, position: rect.center,
            netID: routeNetID(from: properties, netIDByName: netIDByName), properties: properties,
            sourceProperties: sourceProperties(boundary.properties))
    }

    // Standard mask records preserve only terminals bound to actual DEF source metal.
    // Geometry is reused, never synthesized from a point or a default pin width.
    private func appendSourceBoundPorts(
        _ cell: LayoutCell, dbu: Double, reverseLayerMap: ReverseLayerMap,
        elements: inout [IRElement]
    ) throws {
        let sourceShapes = cell.shapes.filter { $0.properties["def.pin.name"] != nil }
        var names: Set<String> = []
        var identities: Set<UUID> = []
        for shape in sourceShapes {
            guard let name = shape.properties["def.pin.name"],
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  names.insert(name.uppercased()).inserted else {
                throw LayoutIOError.unsupportedSourcePin("Ambiguous source-bound terminal in cell '\(cell.name)'")
            }
            let pins = cell.pins.filter { $0.name == name }
            guard pins.count == 1, let pin = pins.first, identities.insert(pin.id).inserted,
                  cell.pins.filter({ $0.name.uppercased() == name.uppercased() }).count == 1,
                  !cell.labels.contains(where: { $0.text.uppercased() == name.uppercased() }),
                  pin.layer == shape.layer, let netID = pin.netID, shape.netID == netID,
                  cell.nets.filter({ $0.id == netID }).count == 1,
                  let net = cell.nets.first(where: { $0.id == netID }),
                  !net.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  pin.size.width.isFinite, pin.size.height.isFinite,
                  pin.size.width > 0, pin.size.height > 0 else {
                throw LayoutIOError.unsupportedSourcePin("Terminal '\(name)' requires unique source metal, layer and declared net")
            }
            let matches = elements.indices.filter { index in
                guard case .boundary(let boundary) = elements[index] else { return false }
                return propertyValue(boundary.properties, for: "def.pin.name") == name
            }
            guard matches.count == 1, let index = matches.first,
                  case .boundary(var boundary) = elements[index], viaDefinitionID(from: boundary.properties) == nil,
                  let rect = sourcePortRectangle(boundary.points, dbu: dbu) else {
                throw LayoutIOError.unsupportedSourcePin("Terminal '\(name)' requires one exact rectangular source BOUNDARY")
            }
            let sourcePoints: [LayoutPoint]
            switch shape.geometry {
            case .rect(let value):
                sourcePoints = [.init(x: value.minX, y: value.minY), .init(x: value.maxX, y: value.maxY)]
            case .polygon(let value): sourcePoints = value.points
            case .path:
                throw LayoutIOError.unsupportedSourcePin("Terminal '\(name)' does not have a rectangular source boundary")
            }
            for point in sourcePoints { try requireSourcePortGrid(point, dbu: dbu) }
            try requireSourcePortGrid(pin.position, dbu: dbu)
            try requireSourcePortGrid(.init(x: pin.position.x - pin.size.width / 2,
                y: pin.position.y - pin.size.height / 2), dbu: dbu)
            try requireSourcePortGrid(.init(x: pin.position.x + pin.size.width / 2,
                y: pin.position.y + pin.size.height / 2), dbu: dbu)
            let center = try micronToDBU(pin.position, dbu: dbu, context: "source terminal center")
            let pinBounds = try rectBoundaryPoints(.init(origin: .init(x: pin.position.x - pin.size.width / 2,
                y: pin.position.y - pin.size.height / 2), size: pin.size), dbu: dbu, context: "source terminal bounds")
            guard sourcePortRectangle(pinBounds, dbu: dbu) == rect,
                  try micronToDBU(rect.center, dbu: dbu, context: "source metal center") == center,
                  shape.properties[Self.defRouteNetNamePropertyName].map({ $0 == net.name }) ?? true else {
                throw LayoutIOError.unsupportedSourcePin("Terminal '\(name)' disagrees with its source geometry or net")
            }
            var metadata = ["def.pin.id": pin.id.uuidString, "def.pin.name": name,
                "def.pin.netName": net.name, "def.pin.role": pin.role.rawValue]
            if let direction = pin.direction { metadata["def.pin.direction"] = direction.rawValue }
            var properties = layoutProperties(from: boundary.properties)
            guard pin.direction != nil || properties["def.pin.direction"] == nil else {
                throw LayoutIOError.unsupportedSourcePin("Source terminal direction was removed without its annotation")
            }
            for (key, value) in metadata {
                guard properties[key].map({ $0 == value }) ?? true else {
                    throw LayoutIOError.unsupportedSourcePin("Conflicting source terminal annotation '\(key)'")
                }
                properties[key] = value
            }
            boundary.properties = irProperties(from: properties, source: sourceProperties(boundary.properties))
            elements[index] = .boundary(boundary)
            let (layer, texttype) = try exportedLabelLayerPair(pin.layer, reverseLayerMap: reverseLayerMap,
                context: "source terminal '\(name)'")
            var textProperties = LayoutProperty.projection(of: pin.sourceProperties)
            for (key, value) in metadata { textProperties[key] = value }
            elements.append(.text(.init(layer: layer, texttype: texttype, position: center,
                string: name, properties: irProperties(from: textProperties, source: pin.sourceProperties))))
        }
    }

    private func importedSourceBoundPorts(
        _ cell: IRCell, dbu: Double, layerMap: LayerMap, netIDByName: [String: UUID]
    ) throws -> [LayoutPin] {
        var boundaries: [IRBoundary] = [], texts: [IRText] = []
        for element in cell.elements {
            switch element {
            case .boundary(let boundary) where propertyValue(boundary.properties, for: "def.pin.name") != nil:
                boundaries.append(boundary)
            case .text(let text) where propertyValue(text.properties, for: "def.pin.id") != nil:
                texts.append(text)
            default: continue
            }
        }
        guard boundaries.count == texts.count else {
            throw LayoutIOError.unsupportedSourcePin("Unpaired source-bound terminal records in cell '\(cell.name)'")
        }
        var pins: [LayoutPin] = [], identities: Set<UUID> = [], names: Set<String> = []
        for boundary in boundaries {
            let metadata = try sourcePortMetadata(boundary.properties)
            guard let id = metadata["def.pin.id"].flatMap(UUID.init(uuidString:)), identities.insert(id).inserted,
                  let name = metadata["def.pin.name"], names.insert(name.uppercased()).inserted,
                  let netName = metadata["def.pin.netName"], let netID = netIDByName[netName],
                  let role = metadata["def.pin.role"].flatMap(LayoutPinRole.init(rawValue:)),
                  let rect = sourcePortRectangle(boundary.points, dbu: dbu),
                  viaDefinitionID(from: boundary.properties) == nil,
                  boundary.properties.filter({ propertyValue($0.value, for: Self.defRouteNetNamePropertyName) != nil }).count <= 1,
                  propertyValue(boundary.properties, for: Self.defRouteNetNamePropertyName).map({ $0 == netName }) ?? true else {
                throw LayoutIOError.unsupportedSourcePin("Invalid source-bound terminal BOUNDARY in cell '\(cell.name)'")
            }
            let paired = texts.filter { propertyValue($0.properties, for: "def.pin.id") == id.uuidString }
            guard paired.count == 1, let text = paired.first, text.transform == .identity,
                  text.string == name, try sourcePortMetadata(text.properties) == metadata,
                  try micronToDBU(rect.center, dbu: dbu, context: "source port center") == text.position,
                  layerMap.tech.layers.filter({ $0.gdsLayer == Int(boundary.layer) && $0.gdsDatatype == Int(boundary.datatype) }).count == 1,
                  layerMap.tech.layers.filter({ $0.gdsLayer == Int(text.layer) && $0.gdsDatatype == Int(text.texttype) }).count == 1,
                  let layer = layerMap.ids[.init(gdsLayer: Int(boundary.layer), gdsDatatype: Int(boundary.datatype))],
                  layerMap.textIDs[.init(gdsLayer: Int(text.layer), gdsDatatype: Int(text.texttype))] == layer,
                  !cell.elements.contains(where: { element in
                      guard case .text(let other) = element, propertyValue(other.properties, for: "def.pin.id") == nil else { return false }
                      return other.string.uppercased() == name.uppercased()
                  }) else {
                throw LayoutIOError.unsupportedSourcePin("Ambiguous or conflicting source terminal TEXT in cell '\(cell.name)'")
            }
            let direction = metadata["def.pin.direction"].flatMap(LayoutPinDirection.init(rawValue:))
            guard metadata["def.pin.direction"] == nil || direction != nil else {
                throw LayoutIOError.unsupportedSourcePin("Invalid source terminal direction")
            }
            pins.append(.init(id: id, name: name, position: rect.center, size: rect.size,
                layer: layer, netID: netID, role: role, direction: direction,
                sourceProperties: sourceProperties(text.properties)))
        }
        return pins
    }

    private func sourcePortMetadata(_ properties: [IRProperty]) throws -> [String: String] {
        let required = ["def.pin.id", "def.pin.name", "def.pin.netName", "def.pin.role"]
        var result: [String: String] = [:]
        for key in required + ["def.pin.direction"] {
            let matches = properties.compactMap { propertyValue($0.value, for: key) }
            guard matches.count <= 1, (!required.contains(key) || matches.count == 1),
                  matches.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw LayoutIOError.unsupportedSourcePin("Missing or ambiguous source terminal annotation '\(key)'")
            }
            result[key] = matches.first
        }
        return result
    }

    private func requireSourcePortGrid(_ point: LayoutPoint, dbu: Double) throws {
        for value in [point.x, point.y] {
            let raw = value * dbu
            guard raw.isFinite, abs(raw - raw.rounded()) <= 4 * raw.ulp else {
                throw LayoutIOError.unsupportedSourcePin("Source terminal is not on the standard database grid")
            }
        }
    }

    private func sourcePortRectangle(_ source: [IRPoint], dbu: Double) -> LayoutRect? {
        var points = source
        if points.first == points.last { points.removeLast() }
        guard points.count == 4, Set(points).count == 4,
              Set(points.map(\.x)).count == 2, Set(points.map(\.y)).count == 2,
              let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              minX < maxX, minY < maxY,
              (Int64(minX) + Int64(maxX)) % 2 == 0,
              (Int64(minY) + Int64(maxY)) % 2 == 0 else { return nil }
        for index in points.indices {
            let a = points[index], b = points[(index + 1) % 4]
            guard (a.x == b.x) != (a.y == b.y) else { return nil }
        }
        return .init(origin: .init(x: Double(minX) / dbu, y: Double(minY) / dbu),
            size: .init(width: Double(Int64(maxX) - Int64(minX)) / dbu,
                height: Double(Int64(maxY) - Int64(minY)) / dbu))
    }

    // MARK: - Private: Export helpers

    private func convertToIRCell(
        _ cell: LayoutCell,
        dbu: Double,
        reverseLayerMap: ReverseLayerMap,
        cellIDToName: [UUID: String],
        includeDEFRouteMetadata: Bool
    ) throws -> IRCell {
        var elements: [IRElement] = []
        if !includeDEFRouteMetadata, cell.shapes.contains(where: { $0.properties["def.pin.name"] != nil }) {
            guard Set(cell.nets.map(\.id)).count == cell.nets.count,
                  Set(cell.nets.map(\.name)).count == cell.nets.count else {
                throw LayoutIOError.unsupportedSourcePin("Source terminal nets require unique canonical identities and names")
            }
        }
        let netNameByID = Dictionary(uniqueKeysWithValues: cell.nets.map { ($0.id, $0.name) })

        for shape in cell.shapes {
            let (layer, datatype) = try exportedLayerPair(shape.layer, reverseLayerMap: reverseLayerMap, context: "shape '\(shape.id)' in cell '\(cell.name)'")
            let shapeProperties = routedShapeProperties(
                shape,
                layerID: shape.layer,
                reverseLayerMap: reverseLayerMap,
                netNameByID: netNameByID,
                includeDEFRouteMetadata: includeDEFRouteMetadata
            )
            switch shape.geometry {
            case .polygon(let poly):
                var pts = try poly.points.map {
                    try micronToDBU($0, dbu: dbu, context: "polygon shape '\(shape.id)' in cell '\(cell.name)'")
                }
                // Close the polygon for GDSII
                if let first = pts.first, pts.last != first {
                    pts.append(first)
                }
                elements.append(.boundary(IRBoundary(
                    layer: layer,
                    datatype: datatype,
                    points: pts,
                    properties: irProperties(from: shapeProperties, source: shape.sourceProperties)
                )))
            case .rect(let rect):
                let pts = try rectBoundaryPoints(
                    rect,
                    dbu: dbu,
                    context: "rect shape '\(shape.id)' in cell '\(cell.name)'"
                )
                elements.append(.boundary(IRBoundary(
                    layer: layer,
                    datatype: datatype,
                    points: pts,
                    properties: irProperties(from: shapeProperties, source: shape.sourceProperties)
                )))
            case .path(let path):
                guard path.isValid else { throw LayoutIOError.conversionFailed("Invalid canonical path") }
                let irPathType: IRPathType
                var beginExtension: Int32?, endExtension: Int32?
                switch path.endCap {
                case .truncate: irPathType = .flush
                case .round: irPathType = .round
                case .extend: irPathType = .halfWidthExtend
                case .custom(let begin, let end):
                    irPathType = .customExtension
                    beginExtension = try checkedPathExtension(begin, dbu: dbu)
                    endExtension = try checkedPathExtension(end, dbu: dbu)
                }
                elements.append(.path(IRPath(
                    layer: layer, datatype: datatype,
                    pathType: irPathType,
                    width: try micronWidthToDBU(
                        path.width,
                        dbu: dbu,
                        context: "path shape '\(shape.id)' in cell '\(cell.name)'"
                    ),
                    points: try path.points.map {
                        try micronToDBU(
                            $0,
                            dbu: dbu,
                            context: "path shape '\(shape.id)' in cell '\(cell.name)'"
                        )
                    },
                    properties: irProperties(from: shapeProperties, source: shape.sourceProperties),
                    beginExtension: beginExtension, endExtension: endExtension
                )))
            }
        }

        for via in cell.vias {
            if includeDEFRouteMetadata {
                elements.append(.via(try exportedDEFVia(via, cell: cell, dbu: dbu,
                    reverseLayerMap: reverseLayerMap, netNameByID: netNameByID)))
                continue
            }
            // FIXME(INCOMPLETE_IMPLEMENTATION): Standard via interchange does not preserve local poses.
            // Production GDS/OASIS export must reject transformed vias until every layer footprint
            // and the complete local transform round-trip through the standard via bridge.
            guard via.geometryTransforms.isEmpty else {
                throw LayoutIOError.conversionFailed("Via '\(via.id)' has local geometry transforms unsupported by standard via interchange")
            }
            guard let viaDefinition = reverseLayerMap.tech.viaDefinition(for: via.viaDefinitionID) else {
                throw LayoutIOError.conversionFailed(
                    "Via '\(via.id)' in cell '\(cell.name)' references unknown via definition '\(via.viaDefinitionID)'"
                )
            }
            guard let (layer, datatype) = reverseLayerMap.ids[viaDefinition.cutLayer] else {
                throw LayoutIOError.conversionFailed(
                    "Via definition '\(via.viaDefinitionID)' cut layer '\(viaDefinition.cutLayer)' has no GDS mapping"
                )
            }
            elements.append(.boundary(IRBoundary(
                layer: layer,
                datatype: datatype,
                points: try viaCutBoundaryPoints(via: via, definition: viaDefinition, dbu: dbu),
                properties: standardViaProperties(via)
            )))
        }

        if !includeDEFRouteMetadata {
            try appendSourceBoundPorts(cell, dbu: dbu, reverseLayerMap: reverseLayerMap, elements: &elements)
        }

        for label in cell.labels {
            guard label.transform.translation == .zero, label.transform.rotationDegrees.isFinite,
                  label.transform.magnification.isFinite, label.transform.magnification > 0 else {
                throw LayoutIOError.conversionFailed("Text pose must be finite, positive and translation-free")
            }
            let (layer, texttype) = try exportedLabelLayerPair(
                label.layer,
                reverseLayerMap: reverseLayerMap,
                context: "label '\(label.id)' in cell '\(cell.name)'"
            )
            elements.append(.text(IRText(
                layer: layer, texttype: texttype,
                transform: IRTransform(mirrorX: label.transform.mirrorX != label.transform.mirrorY,
                    magnification: label.transform.magnification,
                    angle: label.transform.rotationDegrees + (label.transform.mirrorX ? 180 : 0)),
                position: try micronToDBU(
                    label.position,
                    dbu: dbu,
                    context: "label '\(label.id)' in cell '\(cell.name)'"
                ),
                string: label.text,
                properties: irProperties(from: label.properties, source: label.sourceProperties)
            )))
        }

        for instance in cell.instances {
            guard let cellName = cellIDToName[instance.cellID] else {
                throw LayoutIOError.conversionFailed(
                    "Instance '\(instance.name)' in cell '\(cell.name)' references missing cell \(instance.cellID)"
                )
            }
            let origin = try micronToDBU(
                instance.transform.translation,
                dbu: dbu,
                context: "instance '\(instance.name)' in cell '\(cell.name)'"
            )
            let transform = IRTransform(
                mirrorX: instance.transform.mirrorX != instance.transform.mirrorY,
                magnification: instance.transform.magnification,
                angle: instance.transform.rotationDegrees + (instance.transform.mirrorX ? 180 : 0)
            )
            if let repetition = instance.repetition,
               repetition.columns > 1 || repetition.rows > 1 {
                // GDSII COLROW is a signed 16-bit record; a wider count
                // cannot be represented, so refuse the export instead of
                // trapping or silently truncating the array.
                guard repetition.columns <= Int(Int16.max),
                      repetition.rows <= Int(Int16.max) else {
                    throw LayoutIOError.conversionFailed(
                        "Instance '\(instance.name)' in cell '\(cell.name)' repeats "
                            + "\(repetition.columns)x\(repetition.rows); GDSII AREF "
                            + "supports at most \(Int16.max) columns/rows. "
                            + "Explode the array before exporting."
                    )
                }
                let colEnd = try micronToDBU(
                    LayoutPoint(
                        x: instance.transform.translation.x + repetition.columnStep.x * Double(repetition.columns),
                        y: instance.transform.translation.y + repetition.columnStep.y * Double(repetition.columns)
                    ),
                    dbu: dbu,
                    context: "array instance '\(instance.name)' column step in cell '\(cell.name)'"
                )
                let rowEnd = try micronToDBU(
                    LayoutPoint(
                        x: instance.transform.translation.x + repetition.rowStep.x * Double(repetition.rows),
                        y: instance.transform.translation.y + repetition.rowStep.y * Double(repetition.rows)
                    ),
                    dbu: dbu,
                    context: "array instance '\(instance.name)' row step in cell '\(cell.name)'"
                )
                elements.append(.arrayRef(IRArrayRef(
                    cellName: cellName,
                    transform: transform,
                    columns: Int16(repetition.columns),
                    rows: Int16(repetition.rows),
                    referencePoints: [origin, colEnd, rowEnd],
                    properties: instanceProperties(instance, targetName: cellName)
                )))
            } else {
                elements.append(.cellRef(IRCellRef(
                    cellName: cellName,
                    origin: origin,
                    transform: transform,
                    properties: instanceProperties(instance, targetName: cellName)
                )))
            }
        }

        return IRCell(
            name: cell.name,
            elements: elements,
            properties: irProperties(from: cellPropertiesForExport(
                cell,
                includeDEFRouteMetadata: includeDEFRouteMetadata
            ), source: cell.sourceProperties)
        )
    }

    private func validateUniqueCellName(_ cell: LayoutCell, in cellIDToName: [UUID: String]) throws {
        let duplicates = cellIDToName.values.filter { $0 == cell.name }.count
        guard duplicates == 1 else {
            throw LayoutIOError.conversionFailed("Duplicate document cell name '\(cell.name)'")
        }
    }

    private func exportedLayerPair(
        _ layerID: LayoutLayerID,
        reverseLayerMap: ReverseLayerMap,
        context: String
    ) throws -> (Int16, Int16) {
        guard let pair = reverseLayerMap.ids[layerID] else {
            throw LayoutIOError.conversionFailed("Layer '\(layerID)' for \(context) has no GDS mapping")
        }
        return pair
    }

    private func viaCutBoundaryPoints(via: LayoutVia, definition: LayoutViaDefinition, dbu: Double) throws -> [IRPoint] {
        let halfWidth = definition.cutSize.width / 2
        let halfHeight = definition.cutSize.height / 2
        let rect = LayoutRect(
            origin: LayoutPoint(x: via.position.x - halfWidth, y: via.position.y - halfHeight),
            size: definition.cutSize
        )
        return try rectBoundaryPoints(
            rect,
            dbu: dbu,
            context: "via '\(via.id)' cut geometry"
        )
    }

    private func rectangle(from points: [IRPoint], dbu: Double) -> LayoutRect? {
        var layoutPoints = points.map { dbuToMicron($0, dbu: dbu) }
        if layoutPoints.count > 1 && layoutPoints.first == layoutPoints.last {
            layoutPoints.removeLast()
        }
        guard layoutPoints.count == 4 else { return nil }
        let xs = Set(layoutPoints.map(\.x))
        let ys = Set(layoutPoints.map(\.y))
        guard xs.count == 2, ys.count == 2 else { return nil }
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
            return nil
        }
        guard maxX > minX, maxY > minY else { return nil }
        return LayoutRect(
            origin: LayoutPoint(x: minX, y: minY),
            size: LayoutSize(width: maxX - minX, height: maxY - minY)
        )
    }

    private func approximatelyEqual(_ lhs: Double, _ rhs: Double, tolerance: Double) -> Bool {
        abs(lhs - rhs) <= max(tolerance, 1e-12)
    }

    private func viaDefinitionID(from properties: [IRProperty]) -> String? {
        for property in properties {
            if property.attribute == Self.viaDefinitionPropertyAttribute {
                return propertyValue(property.value, for: Self.viaDefinitionPropertyName) ?? property.value
            }
            if let value = propertyValue(property.value, for: Self.viaDefinitionPropertyName) {
                return value
            }
        }
        return nil
    }

    private func layoutNets(from properties: [String: String], elements: [IRElement]) -> [LayoutNet] {
        var names: [String] = []
        appendIndexedNetNames(
            countKey: Self.defNetCountPropertyName,
            prefix: Self.defNetPropertyPrefix,
            properties: properties,
            names: &names
        )
        appendIndexedNetNames(
            countKey: Self.defSpecialNetCountPropertyName,
            prefix: Self.defSpecialNetPropertyPrefix,
            properties: properties,
            names: &names
        )
        for element in elements {
            let routeProperties: [IRProperty]
            switch element {
            case .path(let path): routeProperties = path.properties
            case .via(let via): routeProperties = via.properties
            case .boundary(let boundary): routeProperties = boundary.properties
            case .text(let text): routeProperties = text.properties
            default: continue
            }
            if let netName = propertyValue(routeProperties, for: Self.defRouteNetNamePropertyName)
                ?? propertyValue(routeProperties, for: "def.pin.netName"),
               !names.contains(netName) {
                names.append(netName)
            }
        }
        return names.map { LayoutNet(name: $0) }
    }

    private func appendIndexedNetNames(
        countKey: String,
        prefix: String,
        properties: [String: String],
        names: inout [String]
    ) {
        let count = properties[countKey].flatMap(Int.init) ?? 0
        for index in 0..<count {
            guard let name = properties["\(prefix).\(index).name"], !names.contains(name) else {
                continue
            }
            names.append(name)
        }
    }

    private func routeNetID(from properties: [String: String], netIDByName: [String: UUID]) -> UUID? {
        guard let netName = properties[Self.defRouteNetNamePropertyName] ?? properties["def.pin.netName"] else {
            return nil
        }
        return netIDByName[netName]
    }

    private func routeLayerID(
        properties: [String: String],
        gdsLayer: Int,
        gdsDatatype: Int,
        layerMap: LayerMap
    ) -> LayoutLayerID {
        if let layerName = properties[Self.defRouteLayerNamePropertyName],
           let layerID = layerMap.idsByDEFName[normalizedDEFName(layerName)] {
            return layerID
        }
        return resolveLayer(gdsLayer: gdsLayer, gdsDatatype: gdsDatatype, layerMap: layerMap.ids)
    }

    private func exportedDEFVia(_ via: LayoutVia, cell: LayoutCell, dbu: Double,
                                reverseLayerMap: ReverseLayerMap,
                                netNameByID: [UUID: String]) throws -> IRVia {
        let context = "via '\(via.id)' in cell '\(cell.name)'"
        let tech = reverseLayerMap.tech
        let masterCount = tech.vias.filter { $0.id == via.viaDefinitionID }.count
            + tech.contacts.filter { $0.id == via.viaDefinitionID }.count
        guard masterCount == 1, let definition = tech.viaDefinition(for: via.viaDefinitionID),
              let netID = via.netID, let netName = netNameByID[netID],
              !netName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LayoutIOError.conversionFailed("DEF \(context) requires a unique explicit master and declared net")
        }
        var properties = via.properties
        let sourceIntent = properties.keys.contains { $0.hasPrefix("def.route.") }
        let layerID: LayoutLayerID
        if sourceIntent {
            guard let kind = properties[Self.defRouteKindPropertyName],
                  kind == "net" || kind == "specialNet",
                  let status = properties[Self.defRouteStatusPropertyName], !status.isEmpty,
                  properties[Self.defRouteNetNamePropertyName] == netName,
                  let layerName = properties[Self.defRouteLayerNamePropertyName] else {
                throw LayoutIOError.conversionFailed("DEF \(context) has incomplete or conflicting source route intent")
            }
            if kind == "net" {
                guard DEFRouteWire.RouteStatus(rawValue: status) != nil else {
                    throw LayoutIOError.conversionFailed("DEF \(context) has invalid normal route status")
                }
            } else {
                guard DEFRouteSegment.RouteStatus(rawValue: status) != nil,
                      let rawWidth = properties[Self.defRouteWidthPropertyName],
                      let width = Int32(rawWidth), width > 0, width % 2 == 0 else {
                    throw LayoutIOError.conversionFailed("DEF \(context) has invalid special route status or width")
                }
                if let shape = properties["def.route.shape"], DEFRouteSegment.RouteShape(rawValue: shape) == nil {
                    throw LayoutIOError.conversionFailed("DEF \(context) has invalid special route shape")
                }
            }
            let layers = tech.layers.filter {
                ($0.id == definition.bottomLayer || $0.id == definition.topLayer)
                    && ($0.id.name.caseInsensitiveCompare(layerName) == .orderedSame
                        || $0.displayName.caseInsensitiveCompare(layerName) == .orderedSame)
            }
            guard layers.count == 1 else {
                throw LayoutIOError.conversionFailed("DEF \(context) has an unresolved or ambiguous source route layer")
            }
            layerID = layers[0].id
        } else {
            // Native serialization policy uses declared canonical facts, not recovered source intent.
            layerID = definition.bottomLayer
            properties[Self.defRouteKindPropertyName] = "net"
            properties[Self.defRouteStatusPropertyName] = "ROUTED"
            properties[Self.defRouteNetNamePropertyName] = netName
            properties[Self.defRouteLayerNamePropertyName] = defLayerName(for: layerID, reverseLayerMap: reverseLayerMap)
        }
        let (layer, _) = try exportedLayerPair(layerID, reverseLayerMap: reverseLayerMap, context: context)
        guard layer > 0 else {
            throw LayoutIOError.conversionFailed("DEF \(context) requires a positive declared routing layer")
        }
        var x = LayoutPoint(x: 1, y: 0), y = LayoutPoint(x: 0, y: 1)
        for transform in via.geometryTransforms.reversed() {
            guard transform.rotationDegrees.isFinite,
                  transform.rotationDegrees.truncatingRemainder(dividingBy: 90) == 0,
                  transform.magnification == 1, transform.translation == .zero else {
                throw LayoutIOError.conversionFailed("DEF \(context) requires orthogonal unit local transforms without offsets")
            }
            x = transform.apply(to: x); y = transform.apply(to: y)
        }
        let angle: Double
        switch (x.x, x.y) {
        case (1, 0): angle = 0
        case (0, 1): angle = 90
        case (-1, 0): angle = 180
        case (0, -1): angle = 270
        default: throw LayoutIOError.conversionFailed("DEF \(context) has an unrepresentable local orientation")
        }
        let placement = IRVia(viaName: via.viaDefinitionID,
            origin: try micronToDBU(via.position, dbu: dbu, context: context),
            transform: IRTransform(mirrorX: x.x * y.y - x.y * y.x < 0, angle: angle),
            routeLayer: layer, properties: irProperties(from: properties, source: via.sourceProperties))
        try validateTypedVia(placement, tech: tech, context: context)
        return placement
    }

    private func routedShapeProperties(
        _ shape: LayoutShape,
        layerID: LayoutLayerID,
        reverseLayerMap: ReverseLayerMap,
        netNameByID: [UUID: String],
        includeDEFRouteMetadata: Bool
    ) -> [String: String] {
        var properties = shape.properties
        guard includeDEFRouteMetadata else {
            return properties
        }
        guard case .path = shape.geometry, let netID = shape.netID, let netName = netNameByID[netID] else {
            return properties
        }
        if properties[Self.defRouteKindPropertyName] == nil {
            properties[Self.defRouteKindPropertyName] = "net"
        }
        if properties[Self.defRouteNetNamePropertyName] == nil {
            properties[Self.defRouteNetNamePropertyName] = netName
        }
        if properties[Self.defRouteStatusPropertyName] == nil {
            properties[Self.defRouteStatusPropertyName] = "ROUTED"
        }
        if properties[Self.defRouteLayerNamePropertyName] == nil {
            properties[Self.defRouteLayerNamePropertyName] = defLayerName(for: layerID, reverseLayerMap: reverseLayerMap)
        }
        return properties
    }

    private func defLayerName(for layerID: LayoutLayerID, reverseLayerMap: ReverseLayerMap) -> String {
        reverseLayerMap.tech.layerDefinition(for: layerID)?.id.name ?? layerID.name
    }

    private func cellPropertiesForExport(_ cell: LayoutCell, includeDEFRouteMetadata: Bool) -> [String: String] {
        var properties = cell.properties
        guard includeDEFRouteMetadata,
              properties[Self.defNetCountPropertyName] == nil,
              properties[Self.defSpecialNetCountPropertyName] == nil,
              !cell.nets.isEmpty else {
            return properties
        }
        properties[Self.defNetCountPropertyName] = String(cell.nets.count)
        for (index, net) in cell.nets.enumerated() {
            properties["\(Self.defNetPropertyPrefix).\(index).name"] = net.name
        }
        return properties
    }

    private func propertyValue(_ rawValue: String, for key: String) -> String? {
        let parts = rawValue.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == key else { return nil }
        return String(parts[1])
    }

    private func propertyValue(_ properties: [IRProperty], for key: String) -> String? {
        for property in properties {
            if let value = propertyValue(property.value, for: key) {
                return value
            }
        }
        return nil
    }

    private func sourceProperties(_ records: [IRProperty]) -> [LayoutProperty] {
        records.map { LayoutProperty(attribute: $0.attribute, value: $0.value) }
    }

    private func layoutProperties(from properties: [IRProperty]) -> [String: String] {
        LayoutProperty.projection(of: sourceProperties(properties))
    }

    private func irProperties(from properties: [String: String], source: [LayoutProperty] = []) -> [IRProperty] {
        LayoutProperty.reconciled(source, with: properties).map { IRProperty(attribute: $0.attribute, value: $0.value) }
    }

    private func standardViaProperties(_ via: LayoutVia) -> [IRProperty] {
        var properties = via.properties
        properties[Self.viaDefinitionPropertyName] = via.viaDefinitionID
        var source = via.sourceProperties
        if !source.contains(where: { propertyValue($0.value, for: Self.viaDefinitionPropertyName) != nil }) {
            source.append(LayoutProperty(attribute: Self.viaDefinitionPropertyAttribute,
                value: "\(Self.viaDefinitionPropertyName)=\(via.viaDefinitionID)"))
        }
        return irProperties(from: properties, source: source)
    }

    private func decodeSpecialRoutePoints(_ rawValue: String) -> [DecodedSpecialRoutePoint] {
        guard !rawValue.isEmpty else { return [] }
        return rawValue.split(separator: "|", omittingEmptySubsequences: false).map { item in
            let parts = item.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            let x = parts.count > 0 && parts[0] != "*" ? Int32(parts[0]) : nil
            let y = parts.count > 1 && parts[1] != "*" ? Int32(parts[1]) : nil
            let viaName = parts.count > 3 && parts[3] != "*" ? unescape(parts[3]) : nil
            return DecodedSpecialRoutePoint(x: x, y: y, viaName: viaName)
        }
    }

    private struct DecodedSpecialRoutePoint {
        let x: Int32?
        let y: Int32?
        let viaName: String?

        func resolved(previous: IRPoint?) -> IRPoint {
            IRPoint(
                x: x ?? previous?.x ?? 0,
                y: y ?? previous?.y ?? 0
            )
        }
    }

    private func unescape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "%2C", with: ",")
            .replacingOccurrences(of: "%2F", with: "/")
            .replacingOccurrences(of: "%7C", with: "|")
            .replacingOccurrences(of: "%25", with: "%")
    }

    private func instanceProperties(_ instance: LayoutInstance, targetName: String) -> [IRProperty] {
        var properties = instance.properties
        if properties[Self.defComponentNamePropertyName] != nil || instance.name != targetName {
            properties[Self.defComponentNamePropertyName] = instance.name
        }
        return irProperties(from: properties, source: instance.sourceProperties)
    }

    private func propertyKeyValue(_ rawValue: String) -> (key: String, value: String)? {
        let parts = rawValue.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return nil }
        return (String(parts[0]), String(parts[1]))
    }

    private func uniquePropertyKey(_ base: String, in properties: [String: String]) -> String {
        if properties[base] == nil {
            return base
        }
        var index = 1
        while properties["\(base).\(index)"] != nil {
            index += 1
        }
        return "\(base).\(index)"
    }

    private func validateExactGrid(_ document: LayoutDocument, tech: LayoutTechDatabase, dbu: Double) throws {
        func value(_ coordinate: Double) throws {
            let raw = coordinate * dbu
            guard raw.isFinite, abs(raw - raw.rounded()) <= 4 * raw.ulp else {
                throw LayoutIOError.conversionFailed("Exact standard output requires coordinates on the database grid; select nearest quantization explicitly to round")
            }
            _ = try checkedDBUValue(raw, context: "exact standard output")
        }
        func point(_ point: LayoutPoint) throws { try value(point.x); try value(point.y) }
        for cell in document.cells {
            for shape in cell.shapes {
                switch shape.geometry {
                case .rect(let rect): for corner in rect.toPolygon().points { try point(corner) }
                case .polygon(let polygon): for corner in polygon.points { try point(corner) }
                case .path(let path):
                    for corner in path.points { try point(corner) }
                    try value(path.width)
                    if case .custom(let begin, let end) = path.endCap { try value(begin); try value(end) }
                }
            }
            for label in cell.labels { try point(label.position) }
            for via in cell.vias {
                try point(via.position)
                if let definition = tech.viaDefinition(for: via.viaDefinitionID), via.geometryTransforms.isEmpty {
                    try value(via.position.x - definition.cutSize.width / 2)
                    try value(via.position.x + definition.cutSize.width / 2)
                    try value(via.position.y - definition.cutSize.height / 2)
                    try value(via.position.y + definition.cutSize.height / 2)
                }
            }
            for instance in cell.instances {
                try point(instance.transform.translation)
                if let repetition = instance.repetition {
                    try point(.init(x: instance.transform.translation.x + repetition.columnStep.x * Double(repetition.columns),
                        y: instance.transform.translation.y + repetition.columnStep.y * Double(repetition.columns)))
                    try point(.init(x: instance.transform.translation.x + repetition.rowStep.x * Double(repetition.rows),
                        y: instance.transform.translation.y + repetition.rowStep.y * Double(repetition.rows)))
                }
            }
        }
    }

    // MARK: - Coordinate conversion

    private func dbuToMicron(_ p: IRPoint, dbu: Double) -> LayoutPoint {
        LayoutPoint(x: Double(p.x) / dbu, y: Double(p.y) / dbu)
    }

    private func rectBoundaryPoints(_ rect: LayoutRect, dbu: Double, context: String) throws -> [IRPoint] {
        try [
            micronToDBU(LayoutPoint(x: rect.minX, y: rect.minY), dbu: dbu, context: context),
            micronToDBU(LayoutPoint(x: rect.maxX, y: rect.minY), dbu: dbu, context: context),
            micronToDBU(LayoutPoint(x: rect.maxX, y: rect.maxY), dbu: dbu, context: context),
            micronToDBU(LayoutPoint(x: rect.minX, y: rect.maxY), dbu: dbu, context: context),
            micronToDBU(LayoutPoint(x: rect.minX, y: rect.minY), dbu: dbu, context: context),
        ]
    }

    private func micronToDBU(_ p: LayoutPoint, dbu: Double, context: String) throws -> IRPoint {
        IRPoint(
            x: try checkedDBUCoordinate(p.x, dbu: dbu, axis: "x", context: context),
            y: try checkedDBUCoordinate(p.y, dbu: dbu, axis: "y", context: context)
        )
    }

    private func micronWidthToDBU(_ width: Double, dbu: Double, context: String) throws -> Int32 {
        guard width.isFinite, width > 0 else {
            throw LayoutIOError.conversionFailed(
                "Invalid non-positive or non-finite width \(width) for \(context)"
            )
        }
        let converted = try checkedDBUValue(width * dbu, context: "\(context) width")
        guard converted > 0 else {
            throw LayoutIOError.conversionFailed(
                "Width \(width) for \(context) rounds to zero database units"
            )
        }
        return converted
    }

    private func checkedDBUCoordinate(
        _ value: Double,
        dbu: Double,
        axis: String,
        context: String
    ) throws -> Int32 {
        guard value.isFinite else {
            throw LayoutIOError.conversionFailed("Non-finite \(axis) coordinate for \(context)")
        }
        return try checkedDBUValue(value * dbu, context: "\(context) \(axis) coordinate")
    }

    private func checkedPathExtension(_ value: Double, dbu: Double) throws -> Int32 {
        let raw = value * dbu
        let rounded = raw.rounded()
        guard raw.isFinite, abs(raw - rounded) <= 4 * raw.ulp else {
            throw LayoutIOError.conversionFailed("Path extension is not on the output database grid")
        }
        return try checkedDBUValue(raw, context: "path endpoint extension")
    }

    private func checkedDBUValue(_ rawValue: Double, context: String) throws -> Int32 {
        guard rawValue.isFinite else {
            throw LayoutIOError.conversionFailed("Non-finite DBU value for \(context)")
        }
        let rounded = rawValue.rounded()
        guard rounded >= Double(Int32.min), rounded <= Double(Int32.max) else {
            throw LayoutIOError.conversionFailed(
                "DBU value \(rounded) for \(context) is outside Int32 range"
            )
        }
        return Int32(rounded)
    }

    // MARK: - Layer mapping

    private struct LayerKey: Hashable {
        let gdsLayer: Int
        let gdsDatatype: Int
    }

    private struct LayerMap {
        let ids: [LayerKey: LayoutLayerID]
        let textIDs: [LayerKey: LayoutLayerID]
        let idsByDEFName: [String: LayoutLayerID]
        let tech: LayoutTechDatabase
    }

    private struct ReverseLayerMap {
        let ids: [LayoutLayerID: (Int16, Int16)]
        let labelIDsByName: [String: (Int16, Int16)]
        let tech: LayoutTechDatabase
    }

    private func buildLayerMap(tech: LayoutTechDatabase) -> LayerMap {
        var map: [LayerKey: LayoutLayerID] = [:]
        var textMap: [LayerKey: LayoutLayerID] = [:]
        var names: [String: LayoutLayerID] = [:]
        for def in tech.layers {
            let key = LayerKey(gdsLayer: def.gdsLayer, gdsDatatype: def.gdsDatatype)
            map[key] = def.id
            textMap[key] = def.id
            names[normalizedDEFName(def.id.name)] = def.id
            names[normalizedDEFName(def.displayName)] = def.id
        }
        // A GDS text record carries its semantic purpose in TEXTTYPE. The
        // editor model already carries that semantic in LayoutLabel itself,
        // so expose the conductor layer as the label's layer. This keeps a
        // label on met1 connected to met1 while preserving the foundry's
        // distinct met1/label GDS pair at the serialization boundary.
        for def in tech.layers where def.id.purpose == "label" {
            let conductorID = tech.layers.first {
                $0.id.name == def.id.name && $0.id.purpose == "drawing"
            }?.id ?? def.id
            let key = LayerKey(gdsLayer: def.gdsLayer, gdsDatatype: def.gdsDatatype)
            textMap[key] = conductorID
        }
        return LayerMap(ids: map, textIDs: textMap, idsByDEFName: names, tech: tech)
    }

    private func buildReverseLayerMap(tech: LayoutTechDatabase) throws -> ReverseLayerMap {
        var map: [LayoutLayerID: (Int16, Int16)] = [:]
        var labelMap: [String: (Int16, Int16)] = [:]
        for def in tech.layers {
            guard def.gdsLayer >= Int(Int16.min), def.gdsLayer <= Int(Int16.max),
                  def.gdsDatatype >= Int(Int16.min), def.gdsDatatype <= Int(Int16.max) else {
                throw LayoutIOError.conversionFailed(
                    "Layer '\(def.id)' has GDS layer/datatype outside Int16 range"
                )
            }
            let pair = (Int16(def.gdsLayer), Int16(def.gdsDatatype))
            guard map[def.id] == nil else {
                throw LayoutIOError.conversionFailed(
                    "Technology has duplicate layer identifier '\(def.id.name)/\(def.id.purpose)'"
                )
            }
            map[def.id] = pair
            if def.id.purpose == "label" {
                labelMap[def.id.name] = pair
            }
        }
        return ReverseLayerMap(ids: map, labelIDsByName: labelMap, tech: tech)
    }

    private func exportedLabelLayerPair(
        _ layerID: LayoutLayerID,
        reverseLayerMap: ReverseLayerMap,
        context: String
    ) throws -> (Int16, Int16) {
        if let pair = reverseLayerMap.labelIDsByName[layerID.name] {
            return pair
        }
        return try exportedLayerPair(
            layerID,
            reverseLayerMap: reverseLayerMap,
            context: context
        )
    }

    private func resolveLayer(gdsLayer: Int, gdsDatatype: Int, layerMap: [LayerKey: LayoutLayerID]) -> LayoutLayerID {
        if let id = layerMap[LayerKey(gdsLayer: gdsLayer, gdsDatatype: gdsDatatype)] {
            return id
        }
        // Fallback: create a layer ID from numbers
        return LayoutLayerID(name: "L\(gdsLayer)", purpose: "D\(gdsDatatype)")
    }

    private func normalizedDEFName(_ value: String) -> String {
        value
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

}
