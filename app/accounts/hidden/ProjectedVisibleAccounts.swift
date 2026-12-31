import Kit

/// The accounts that are not hidden, in the list's order. The panel and the status strip show these.
@MainActor public func projectedVisibleAccounts(
    _ accounts: [Account],
    using visibility: any AccountVisibilityControlling
) -> [Account] {
    accounts.filter { visibility.isVisible($0.id) }
}
