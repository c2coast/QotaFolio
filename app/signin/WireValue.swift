import Foundation
import Kit

/// Reads one field of a sign-in's answer without insisting on its JSON type. What a number and a date are is Kit's
/// `Wire`, which every parser of a usage answer reads through too, so the rule of each is said once.
///
/// None of these endpoints publishes a schema, and they do not agree with themselves about types:
/// `deviceauth/usercode` returns `interval` as the JSON **string** `"5"`. A strict decode of it fails, and that one
/// mismatch is enough to stop every ChatGPT sign-in. So a number is read as a number or as the text of one, and a text as
/// a text or as a number. A field that is absent, null or something else reads as nil, and no value stops the app.
nonisolated enum WireValue {
  /// A number, whether it came as one or as its text.
  static func number<Key: CodingKey>(_ key: Key, from container: KeyedDecodingContainer<Key>) -> Double? {
    if let value = try? container.decode(Double.self, forKey: key) { return Wire.number(value) }
    return Wire.number(try? container.decode(String.self, forKey: key))
  }

  /// A text as it came, or a number as it is written.
  static func string<Key: CodingKey>(_ key: Key, from container: KeyedDecodingContainer<Key>) -> String? {
    if let value = try? container.decode(String.self, forKey: key) { return value }
    return figures(key, from: container)?.description
  }

  /// A secret, whether it came as a text or as a whole number. One that came as a text never lands in a plain `String` on
  /// the way.
  static func secret<Key: CodingKey>(_ key: Key, from container: KeyedDecodingContainer<Key>) -> SecretString? {
    if let value = try? container.decode(SecretString.self, forKey: key) { return value }
    guard let figures = figures(key, from: container), figures.isWhole else { return nil }
    return SecretString(figures.description)
  }

  /// A time, in the spellings of `Wire.date`.
  static func date<Key: CodingKey>(_ key: Key, from container: KeyedDecodingContainer<Key>) -> Date? {
    Wire.date(try? container.decode(String.self, forKey: key))
  }

  /// A number of at most 38 figures, each of them as it was sent. A `Double` keeps the first sixteen or so, and an `Int64`
  /// has no room for a number past 2^63.
  private static func figures<Key: CodingKey>(_ key: Key, from container: KeyedDecodingContainer<Key>) -> Decimal? {
    guard let number = try? container.decode(Decimal.self, forKey: key),
          number.magnitude < Decimal(sign: .plus, exponent: 38, significand: 1) else { return nil }
    return number
  }
}

private nonisolated extension Decimal {
  var isWhole: Bool {
    var (number, whole) = (self, Decimal())
    NSDecimalRound(&whole, &number, 0, .plain)
    return whole == self
  }
}
