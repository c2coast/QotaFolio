import Foundation
import QotaFolioModel

/// What an envelope is made from, what it hands out, when it must be refreshed, and what a refresh
/// makes of it. Pure: the clock and the provider's answer come in as values. The bytes the envelope
/// is kept in are `StoredTokenEnvelope.swift`, and what a provider's sign-in always holds is its
/// `TokenShape`.
nonisolated extension StoredTokenEnvelope {
    /// The envelope of these tokens, or none when they could never be used: a token that is empty, a
    /// time that is not finite, no expiry where the provider's grant always says one, or no account,
    /// or one where its grant carries none.
    static func whole(
        revision: CredentialRevision,
        receivedAt: Date,
        provider: AccountProvider,
        accessToken: SecretString,
        refreshToken: SecretString,
        expiresAt: Date?,
        account: SecretString?
    ) -> StoredTokenEnvelope? {
        let shape = ProviderSignIns.token(for: provider)
        guard receivedAt.timeIntervalSinceReferenceDate.isFinite,
              !accessToken.isEmpty, !refreshToken.isEmpty,
              expiresAt?.timeIntervalSinceReferenceDate.isFinite != false,
              expiresAt != nil || !shape.alwaysExpires,
              (account != nil) == (shape.accountKey != nil), account?.isEmpty != true else {
            return nil
        }
        return StoredTokenEnvelope(
            revision: revision, receivedAt: receivedAt, provider: provider, accessToken: accessToken,
            refreshToken: refreshToken, expiresAt: expiresAt, account: account
        )
    }

    /// The envelope a new sign-in is kept in, refused when its tokens could never be used.
    init(
        issued tokens: OAuthTokenSet,
        provider: AccountProvider,
        revision: CredentialRevision,
        receivedAt: Date
    ) throws {
        guard tokens.provider == provider else {
            throw TokenVaultError.providerMismatch
        }
        guard let envelope = Self.whole(
            revision: revision, receivedAt: receivedAt, provider: provider, accessToken: tokens.accessToken,
            refreshToken: tokens.refreshToken, expiresAt: tokens.expiresAt, account: tokens.account
        ) else {
            throw VaultCommitError.invalidTokenSet
        }
        self = envelope
    }

    /// The envelope a refresh answer makes of this one, under a new revision, keeping what the
    /// answer left out.
    ///
    /// A refresh answer may omit the refresh token or the account, and both mean "keep what you
    /// have" rather than "you no longer have one". Blanking either turns a routine rotation into a
    /// sign-in the user has to redo. The expiry is the answer's own: one it did not say is unknown.
    func rotated(by delta: OAuthTokenRefreshDelta, receivedAt: Date) throws(TokenRefreshError) -> StoredTokenEnvelope {
        guard let rotated = Self.whole(
            revision: CredentialRevision(rawValue: UUID()), receivedAt: receivedAt, provider: provider,
            accessToken: delta.accessToken, refreshToken: delta.refreshToken ?? refreshToken,
            expiresAt: delta.expiresAt, account: delta.account ?? account
        ) else {
            throw .transient(nil)
        }
        return rotated
    }

    /// The moment after which the vault refreshes before it hands the token out: five minutes before
    /// the access token runs out, or the provider's own longest wait after the sign-in was received,
    /// whichever comes first.
    var refreshDeadline: Date {
        // Five minutes, the slack a provider's own command-line client uses. Rotating on the same
        // schedule as the provider's own client keeps two holders of one account from racing each
        // other into a refused refresh token.
        let leeway: TimeInterval = 300
        let byExpiry = expiresAt.map { $0.addingTimeInterval(-leeway) }
        let byAge = shape.refreshAfter.map { receivedAt.addingTimeInterval($0) }
        // `tools/gen` refuses a provider whose grant may not expire and that names no longest wait, so one
        // of the two is always here.
        return [byExpiry, byAge].compactMap { $0 }.min() ?? .distantFuture
    }

    /// What the vault hands a caller: the access half, never the refresh token.
    var token: ValidAccessToken {
        ValidAccessToken(provider: provider, accessToken: accessToken, account: account, revision: revision)
    }
}
