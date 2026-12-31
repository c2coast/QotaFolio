/// How far a resting card steps aside for the one that is carried, in points, down positive: by the carried card's height and
/// the gap between two cards, when it rests between the carried card's own place and the one that it would take.
///
/// - Parameters:
///   - place: the resting card's own, from 0.
///   - from: the carried card's, from 0.
///   - gap: where the carried card would land, as `liftedGap` says it.
///   - height: the carried card's. Before the list knows it, no card steps aside.
///   - cardGap: the space between two cards.
nonisolated func parting(at place: Int, from: Int, toGap gap: Int, height: Double?, cardGap: Double) -> Double {
    guard let height else { return 0 }
    // The gaps are counted with the carried card in its place, so those after it are one more than the place it would take.
    let to = gap > from ? gap - 1 : gap
    if place > from, place <= to { return -(height + cardGap) }
    if place < from, place >= to { return height + cardGap }
    return 0
}
