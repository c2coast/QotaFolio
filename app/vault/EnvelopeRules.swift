import Foundation
import QotaFolioCore

/// What an envelope is made from, what it hands out, when it must be refreshed, and what a refresh
/// makes of it. Pure: the clock and the provider's answer come in as values. The bytes the envelope
/// is kept in are `StoredTokenEnvelope.swift`.
nonisolated extension StoredTokenEnvelope {
    /// The envelope a new sign-in is kept in, refused when its tokens could never be used.
    init(
        issued tokens: OAuthTokenSet,
        provider: AccountProvider,
        revision: CredentialRevision,
        receivedAt: Date
    ) throws {
        guard receivedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw VaultCommitError.invalidTokenSet
        }

        switch tokens {
        case .anthropic(let accessToken, let refreshToken, let expiresAt):
            guard provider == .anthropic else {
                throw TokenVaultError.providerMismatch
            }
            guard expiresAt.timeIntervalSinceReferenceDate.isFinite else {
                throw VaultCommitError.invalidTokenSet
            }
            guard !accessToken.isEmpty, !refreshToken.isEmpty else {
                throw VaultCommitError.invalidTokenSet
            }
            self.init(
                revision: revision,
                receivedAt: receivedAt,
                provider: provider,
                payload: .anthropic(
                    accessToken: accessToken,
                    refreshToken: refreshToken,
                    expiresAt: expiresAt
                )
            )
        case .openai(
            let accessToken,
            let refreshToken,
            let chatGPTAccountID,
            let accessExpiresAt
        ):
            guard provider == .openai else {
                throw TokenVaultError.providerMismatch
            }
            guard accessExpiresAt?.timeIntervalSinceReferenceDate.isFinite != false else {
                throw VaultCommitError.invalidTokenSet
            }
            guard !accessToken.isEmpty,
                  !refreshToken.isEmpty,
                  !chatGPTAccountID.isEmpty else {
                throw VaultCommitError.invalidTokenSet
            }
            self.init(
                revision: revision,
                receivedAt: receivedAt,
                provider: provider,
                payload: .openai(
                    accessToken: accessToken,
                    refreshToken: refreshToken,
                    chatGPTAccountID: chatGPTAccountID,
                    accessExpiresAt: accessExpiresAt
                )
            )
        }
    }

    /// The envelope a refresh answer makes of this one, under a new revision, keeping what the
    /// answer left out.
    ///
    /// OpenAI's refresh answer may omit `refresh_token` or the account id, and both mean "keep
    /// what you have" rather than "you no longer have one". Blanking either turns a routine
    /// rotation into a sign-in the user has to redo.
    func rotated(by delta: OAuthTokenRefreshDelta, receivedAt: Date) throws -> StoredTokenEnvelope {
        let revision = CredentialRevision(rawValue: UUID())
        guard receivedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw TokenRefreshError.transient
        }

        switch (payload, delta) {
        case (
            .anthropic,
            .anthropic(let accessToken, let refreshToken, let expiresIn)
        ):
            guard provider == .anthropic,
                  expiresIn.isFinite,
                  expiresIn > 0 else {
                throw TokenRefreshError.transient
            }
            guard !accessToken.isEmpty, !refreshToken.isEmpty else {
                throw TokenRefreshError.transient
            }
            return StoredTokenEnvelope(
                revision: revision,
                receivedAt: receivedAt,
                provider: .anthropic,
                payload: .anthropic(
                    accessToken: accessToken,
                    refreshToken: refreshToken,
                    expiresAt: receivedAt.addingTimeInterval(expiresIn)
                )
            )
        case (
            .openai(
                _,
                let oldRefreshToken,
                let oldAccountID,
                _
            ),
            .openai(
                let accessToken,
                let refreshToken,
                let accountID,
                let accessExpiresAt
            )
        ):
            guard provider == .openai,
                  accessExpiresAt?.timeIntervalSinceReferenceDate.isFinite != false else {
                throw TokenRefreshError.transient
            }
            guard !accessToken.isEmpty else {
                throw TokenRefreshError.transient
            }
            let mergedRefresh = try refreshToken.map { secret -> SecretString in
                guard !secret.isEmpty else { throw TokenRefreshError.transient }
                return secret
            } ?? oldRefreshToken
            let mergedAccountID = try accountID.map { secret -> SecretString in
                guard !secret.isEmpty else { throw TokenRefreshError.transient }
                return secret
            } ?? oldAccountID
            return StoredTokenEnvelope(
                revision: revision,
                receivedAt: receivedAt,
                provider: .openai,
                payload: .openai(
                    accessToken: accessToken,
                    refreshToken: mergedRefresh,
                    chatGPTAccountID: mergedAccountID,
                    accessExpiresAt: accessExpiresAt
                )
            )
        case (.anthropic, .openai), (.openai, .anthropic):
            throw TokenVaultError.providerMismatch
        }
    }

    /// The moment after which the vault refreshes before it hands the token out.
    var refreshDeadline: Date {
        // Five minutes, which is the slack the Codex CLI itself uses. Rotating on the same
        // schedule as the provider's own client is what keeps two holders of one account
        // from racing each other into `refresh_token_reused`.
        let leeway: TimeInterval = 300
        switch payload {
        case .anthropic(_, _, let expiresAt):
            return expiresAt.addingTimeInterval(-leeway)
        case .openai(_, _, _, let accessExpiresAt):
            // Eight days. An OpenAI refresh token ages out on its own, so a credential nobody
            // has needed for a week still has to rotate before it expires — independently of
            // when the access token happens to run out.
            let rotationDeadline = receivedAt.addingTimeInterval(8 * 24 * 60 * 60)
            guard let accessExpiresAt else { return rotationDeadline }
            return min(accessExpiresAt.addingTimeInterval(-leeway), rotationDeadline)
        }
    }

    /// What the vault hands a caller: the access half, never the refresh token.
    var token: ValidAccessToken {
        switch payload {
        case .anthropic(let accessToken, _, _):
            .anthropic(accessToken: accessToken, revision: revision)
        case .openai(let accessToken, _, let accountID, _):
            .openai(accessToken: accessToken, chatGPTAccountID: accountID, revision: revision)
        }
    }

    /// The half that never leaves the vault, except in the request that refreshes or revokes it.
    var refreshToken: SecretString {
        switch payload {
        case .anthropic(_, let refreshToken, _),
             .openai(_, let refreshToken, _, _):
            refreshToken
        }
    }
}
