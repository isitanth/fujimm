import os

/// The app's unified-log categories, all under one subsystem so a single
/// predicate reads them (the full path, because zsh has a `log` builtin):
///
///     /usr/bin/log show --last 2m --style compact \
///       --predicate 'subsystem == "com.isitanth.FujimmBar"'
///
/// Events worth reading after the fact are logged at `.notice`: `.debug` and
/// `.info` are not shown by `log stream` by default, and an event nobody can
/// see is no evidence. Device names and paths are marked `privacy: .public`
/// where they are logged, or they print as `<private>`.
enum Log {
    static let subsystem = "com.isitanth.FujimmBar"

    /// DiskArbitration callbacks: what appeared, changed or went away.
    static let disks = Logger(subsystem: subsystem, category: "disks")
    /// Every refresh, with what triggered it.
    static let refresh = Logger(subsystem: subsystem, category: "refresh")
    /// The login item: status read, register, unregister.
    static let login = Logger(subsystem: subsystem, category: "login")
    /// Notifications: authorization, what was sent, what was clicked.
    static let notifications = Logger(subsystem: subsystem, category: "notifications")
    /// The menu bar glyph: animations started, Reduce Motion, whether the
    /// item can be seen. Not frames.
    static let glyph = Logger(subsystem: subsystem, category: "glyph")
}
