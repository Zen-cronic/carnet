import Foundation

/// A named set of everyday situations for one pack, so packs from different weeks cover different
/// parts of daily life. Each set pairs two kinds of situation, three scenes each.
struct PackTheme: Sendable, Equatable {
  var id: String
  /// A short name for the pack list, for example "Class and transit".
  var name: String
  /// Shown in the prompt, for example "class and getting around".
  var summary: String
  var situations: [(kind: String, brief: String)]

  static func == (a: PackTheme, b: PackTheme) -> Bool { a.id == b.id }

  static func named(_ id: String) -> PackTheme? { all.first { $0.id == id } }

  static let all: [PackTheme] = [classAndTransit, workAndAppointments, errandsAndFriends]

  static let classAndTransit = PackTheme(
    id: "class-transit",
    name: "Class and transit",
    summary: "French class and getting around the city",
    situations: [
      ("school", "A teacher in an evening French class for adults announces next week's oral test: the day, the time, the room and what to prepare."),
      ("voicemail", "A classmate leaves a voicemail to plan a study session before the test: the place, the time and what to bring."),
      ("school", "Someone at a language school's front desk explains how to sign up for the next session: the deadline, the price and the documents to bring."),
      ("bus", "An announcement on a city bus in Ottawa: a detour because of road work, two stops that are not served, and where to get off instead."),
      ("train", "An announcement at a commuter train station in Toronto: a train is late, the new departure time and the new platform."),
      ("metro", "An announcement in a subway or light-rail station about a weekend closure between two stations, a shuttle bus and when the line reopens."),
    ]
  )

  static let workAndAppointments = PackTheme(
    id: "work-appointments",
    name: "Work and appointments",
    summary: "work at an office and appointments",
    situations: [
      ("meeting", "A manager opens the Monday team meeting at an office in Moncton: a deadline that moved, a new client, and who presents on Thursday."),
      ("voicemail", "The IT help desk leaves a message for an employee: a password to reset, a new laptop to pick up, and the desk's hours."),
      ("office", "An announcement in an office tower: a fire drill on Wednesday, what to do when the alarm sounds, and where to meet outside."),
      ("clinic", "A dental clinic's receptionist calls to confirm a cleaning: the day and time, a cost the insurance does not cover, and the cancellation rule."),
      ("voicemail", "A garage leaves a message: the winter tires are on the car, the price, and when the car can be picked up."),
      ("salon", "A hair salon calls to move an appointment to another day and time, and says the price of the cut."),
    ]
  )

  static let errandsAndFriends = PackTheme(
    id: "errands-friends",
    name: "Errands and friends",
    summary: "shopping, errands and going out with friends",
    situations: [
      ("store", "An announcement in a grocery store in Sudbury: this week's specials with prices, and the store's closing time on Sunday."),
      ("store", "A clerk in a hardware store tells a customer where to find what they need, the price, and the return policy."),
      ("voicemail", "A delivery company leaves a message: a parcel could not be delivered, where to pick it up, the hours and what ID to bring."),
      ("voicemail", "A friend leaves a voicemail to plan Saturday night: supper at a restaurant, the time, and which friends are coming."),
      ("restaurant", "A restaurant in Saint-Boniface, Winnipeg, calls to confirm a table for a group of friends: the time, the number of people, and a deposit."),
      ("event", "A radio announcement for a hockey game or a show downtown: the date, the ticket prices and how to get there by public transit."),
    ]
  )
}

extension ListeningPack {
  /// The theme's short name ("Work and appointments"), or nil for a pack on the default set. Packs made
  /// the same week share a date, so the list needs this to tell them apart.
  nonisolated var themeName: String? { theme.flatMap(PackTheme.named)?.name }
}
