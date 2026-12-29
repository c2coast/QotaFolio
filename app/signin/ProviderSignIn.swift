import Kit

/// A provider's sign-in, as its folder gives it: how a person signs in, the flow, whose account a grant is, how the
/// vault keeps and refreshes the sign-in, and how a grant ends. What is data is its `provider.json`'s `signIn`, and
/// what is code is its `signin/`'s `<Name>SignIn`, on the environment every sign-in is handed. `tools/gen` writes each
/// provider's, `ProviderSignIn.all`, into `SignIns.swift` from the folders of `providers/`.
public struct ProviderSignIn: Sendable {
    let provider: Provider
    /// How a person signs in to the provider.
    public let steps: SignInSteps
    /// The shape of the provider's sign-in in the vault.
    let token: TokenShape
    /// A new sign-in flow of the provider, for one attempt.
    public let flow: @Sendable (ProviderEnvironment) -> any OAuthTokenAcquirer
    /// Whose account a grant is.
    public let identity: @Sendable (ProviderEnvironment) -> any ProviderIdentityFetching
    /// How the vault refreshes the provider's sign-in.
    let refresh: any GrantRefreshing
    /// How a grant of the provider ends at the provider, for one whose folder names a `revoke` address.
    public let revoke: (@Sendable (ProviderEnvironment) -> any GrantRevoking)?

    /// The provider's sign-in. `tools/gen` writes `ProviderSignIn.all` and `Provider.all` from the same folders, so
    /// every provider has its sign-in.
    public static func of(_ provider: Provider) -> ProviderSignIn {
        guard let signIn = all.first(where: { $0.provider == provider }) else {
            preconditionFailure("\(provider.rawValue) has no sign-in: run tools/gen, which writes the providers and their sign-ins from the same folders.")
        }
        return signIn
    }
}
