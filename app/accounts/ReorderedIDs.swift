import QotaFolioModel

public nonisolated func reorderedIDs(
    _ current: [AccountID],
    moving id: AccountID,
    toGap gap: Int
) -> [AccountID] {
    guard let from = current.firstIndex(of: id) else { return current }
    let boundedGap = min(max(gap, 0), current.count)
    let insertionIndex = boundedGap > from ? boundedGap - 1 : boundedGap
    guard insertionIndex != from else { return current }

    var result = current
    result.remove(at: from)
    result.insert(id, at: insertionIndex)
    return result
}
