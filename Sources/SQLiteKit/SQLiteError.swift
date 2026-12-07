import CSQLite

/// A failed SQLite call: the result code and the message SQLite attached to it.
public struct SQLiteError: Error, Equatable, Sendable {
    public let code: Int32
    public let message: String

    public init(code: Int32, message: String) {
        self.code = code
        self.message = message
    }

    /// Builds the error for the last failed call on a connection.
    ///
    /// The message is the connection's only when the connection holds the code the call returned. Some calls refuse
    /// without writing their error to the connection, `sqlite3_create_function_v2` with a name over 255 bytes among
    /// them, and the connection then still holds the call before it, its success or another failure. The error then
    /// takes SQLite's text for its own code, as it does when there is no connection at all. The primary codes are
    /// compared, since a call may return a code its connection holds in extended form or the other way round.
    init(handle: OpaquePointer?, code: Int32) {
        self.code = code
        guard let handle, sqlite3_errcode(handle) & 0xff == code & 0xff else {
            self.message = String(cString: sqlite3_errstr(code))
            return
        }
        self.message = String(cString: sqlite3_errmsg(handle))
    }
}
