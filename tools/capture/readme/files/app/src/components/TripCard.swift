import SwiftUI

/// One trip in the list: its cover, where and when, and who is going.
struct TripCard: View {
    let trip: Trip
    var isSelected = false

    private var distance: Measurement<UnitLength> {
        zip(trip.stops, trip.stops.dropFirst())
            .map { Geo.distance(from: $0.position, to: $1.position) }
            .reduce(.init(value: 0, unit: .kilometers), +)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AsyncImage(url: trip.cover.url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.2)
            }
            .frame(height: 140)
            .clipShape(.rect(cornerRadius: 8))

            Text(trip.title)
                .font(.headline)
            Text(Format.dateRange(trip.startsOn, trip.endsOn))
                .foregroundStyle(.secondary)
            Text("\(trip.stops.count) stops · \(distance.formatted())")
                .font(.subheadline)

            HStack(spacing: -6) {
                ForEach(trip.travellers.prefix(3)) { person in
                    Avatar(person: person, size: 28)
                }
                if trip.travellers.count > 3 {
                    Text("+\(trip.travellers.count - 3)")
                        .font(.caption)
                        .padding(.leading, 10)
                }
            }
        }
        .padding()
        .background(isSelected ? Color.accentColor.opacity(0.12) : .clear, in: .rect(cornerRadius: 12))
    }
}
