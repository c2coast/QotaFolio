import Kit

extension ClaudeCodeConnection {
    /// What the Claude Code line reads: the link read again now, as the person may have removed it or installed Claude
    /// Code since the last read, and why the last press of Connect made no link.
    public func reading() -> (connection: Connection, failure: String?) {
        refresh()
        return (state, failure)
    }
}
