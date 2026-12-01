import Foundation
import CoreLocation

/// How full a bus is, in words instead of a seat count. Passio's capacity counts standing room,
/// so a bus a third full has most of its seats taken.
enum Crowding: String {
    case empty = "Empty"
    case kindOfFull = "Kind of full"
    case crowded = "Crowded"
    case full = "Completely full"

    init?(riders: Int?, capacity: Int?) {
        guard let riders, let capacity, capacity > 0 else { return nil }
        let share = Double(riders) / Double(capacity)
        switch share {
        case ..<0.25: self = .empty
        case ..<0.6: self = .kindOfFull
        case ..<0.9: self = .crowded
        default: self = .full
        }
    }
}

struct LiveBus: Identifiable {
    let id: Int                     // Passio deviceId — stable per physical bus
    let number: String              // painted fleet number, e.g. "2146"
    let routeId: String
    let coordinate: CLLocationCoordinate2D
    let headingDegrees: Double?     // 0 = north
    let ridersAboard: Int?          // paxLoad
    let capacity: Int?              // totalCap
    let isStale: Bool               // Passio's own outdated flag

    var crowding: Crowding? { Crowding(riders: ridersAboard, capacity: capacity) }
    /// Riders aboard means it's carrying people, so it's in service even if it's off its usual line.
    var hasRiders: Bool { (ridersAboard ?? 0) > 0 }

    static func from(payload: PassioBusesPayload, allowedRouteIds: Set<String>) -> [LiveBus] {
        payload.buses.values.flatMap { $0 }.compactMap { raw in
            guard let rid = raw.routeId, allowedRouteIds.contains(rid),
                  raw.outOfService != 1,
                  let lat = Double(raw.latitude), let lng = Double(raw.longitude)
            else { return nil }
            return LiveBus(id: raw.deviceId,
                           number: raw.bus ?? String(raw.deviceId),
                           routeId: rid,
                           coordinate: .init(latitude: lat, longitude: lng),
                           headingDegrees: raw.calculatedCourse.flatMap(Double.init),
                           ridersAboard: raw.paxLoad,
                           capacity: raw.totalCap,
                           isStale: raw.outdated == 1)
        }
        .sorted { $0.id < $1.id }
    }
}
