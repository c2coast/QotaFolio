// `QotaFolioModel` split out of this target so that the `qota` command can decode this app's
// files without linking the policy or the words.
// Nothing about that split is any caller's business: every type still arrives with
// `import QotaFolioCore`.
@_exported import QotaFolioModel
