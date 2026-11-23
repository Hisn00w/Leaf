import CoreGraphics

struct DisplayPlacement: Equatable {
    let id: UInt32
    let x: Int32
    let y: Int32
}

enum MainDisplayConfiguration {
    /// Translate the complete desktop so the chosen screen becomes (0, 0).
    /// Relative positions are preserved, including screens left/above the main.
    static func placements(origins: [UInt32: CGPoint], mainID: UInt32) -> [DisplayPlacement]? {
        guard let origin = origins[mainID] else { return nil }
        var result: [DisplayPlacement] = []
        for (id, point) in origins {
            guard let x = Int32(exactly: point.x - origin.x),
                  let y = Int32(exactly: point.y - origin.y) else { return nil }
            result.append(DisplayPlacement(id: id, x: x, y: y))
        }
        return result.sorted { lhs, rhs in
            if lhs.id == rhs.id { return false }
            if lhs.id == mainID { return true }
            if rhs.id == mainID { return false }
            return lhs.id < rhs.id
        }
    }

    static func apply(mainID: UInt32) -> Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var ids = [UInt32](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success,
              ids.prefix(Int(count)).contains(mainID),
              CGDisplayMirrorsDisplay(mainID) == kCGNullDirectDisplay else { return false }
        let origins = Dictionary(uniqueKeysWithValues: ids.prefix(Int(count))
            .filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
            .map { ($0, CGDisplayBounds($0).origin) })
        guard let plan = placements(origins: origins, mainID: mainID) else { return false }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        for placement in plan {
            guard CGConfigureDisplayOrigin(configuration, placement.id, placement.x, placement.y) == .success else {
                CGCancelDisplayConfiguration(configuration)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
    }
}
