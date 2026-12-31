import Kit

@MainActor public func projectedVisibleAccounts(
    _ accounts: [Account],
    using visibility: any AccountVisibilityControlling
) -> [Account] {
    accounts.filter { visibility.isVisible($0.id) }
}
