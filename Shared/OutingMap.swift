// Alpsmigo · core/outings/apple/OutingMap.swift · modifier la source commune.
#if os(iOS)
import SwiftUI
import MapKit

extension Point {
  var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
extension Track {
  var sections: [[CLLocationCoordinate2D]] {
    OutingReplay.sections(fixes) { previous, next in
      next.split || next.time - previous.time > 30
    }.map { range in fixes[range].map { $0.point.coordinate } }
  }
}

extension TrackPoint {
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

extension MKMapView {
    func showOuting(_ points: [TrackPoint], padding: UIEdgeInsets) {
        let sections = OutingReplay.sections(points) { $1.time.timeIntervalSince($0.time) > 30 }
        var bounds = MKMapRect.null
        for range in sections {
            let coordinates = points[range].map(\.coordinate)
            let line = OutingLine.make(coordinates[...], color: .systemGray, width: 3)
            bounds = bounds.union(line.boundingMapRect)
            addOverlay(line, level: .aboveLabels)
        }
        if !bounds.isNull { setVisibleMapRect(bounds, edgePadding: padding, animated: false) }
    }
}

struct OutingLines: MapContent {
    let sections: [[CLLocationCoordinate2D]]
    let color: Color
    var body: some MapContent {
        ForEach(sections.indices, id: \.self) { i in
            MapPolyline(coordinates: sections[i]).stroke(color, lineWidth: 5)
        }
    }
}

final class OutingLine: MKPolyline {
    var color: UIColor = .systemBlue
    var width: CGFloat = 5

    static func make(_ coordinates: ArraySlice<CLLocationCoordinate2D>, color: UIColor, width: CGFloat) -> OutingLine {
        let list = Array(coordinates)
        let line = OutingLine(coordinates: list, count: list.count)
        (line.color, line.width) = (color, width)
        return line
    }

    var renderer: MKPolylineRenderer {
        let renderer = MKPolylineRenderer(polyline: self)
        renderer.strokeColor = color
        renderer.lineWidth = width
        return renderer
    }
}

struct OutingCamera {
    private var distance: CLLocationDistance = 1800
    private var bearingAngle = 0.0
    mutating func camera(position: CLLocationCoordinate2D, ahead: TrackPoint, following: Bool,
                         target: CLLocationDistance, threeD: Bool) -> MKMapCamera {
        distance = following ? distance + (target - distance) * 0.12 : target
        // En 3D, la caméra se tourne doucement vers là où va le participant.
        var heading = 0.0
        if threeD {
            if Geo.distance(position.latitude, position.longitude, ahead.lat, ahead.lon) > 40 {
                let east = (ahead.lon - position.longitude) * cos(position.latitude * .pi / 180)
                let bearing = atan2(east, ahead.lat - position.latitude) * 180 / .pi
                let turn = (bearing - bearingAngle + 540).truncatingRemainder(dividingBy: 360) - 180
                bearingAngle = (bearingAngle + turn * 0.05 + 360).truncatingRemainder(dividingBy: 360)
            }
            heading = bearingAngle
        }
        return MKMapCamera(lookingAtCenter: position, fromDistance: distance,
                                  pitch: threeD ? 65 : 0, heading: heading)
    }
}
#endif
