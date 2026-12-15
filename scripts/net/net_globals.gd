extends RefCounted

# NetGlobals: process-wide multiplayer flags used where no convenient
# instance reference exists (mainly a hook path for headless tests that
# drive a second session node under a custom tree path).
#
# The authoritative multiplayer state is INSTANCE state (net_session.gd role,
# game.gd mp_client_world) so two game instances in one process (the
# automated two-peer tests) never share it. Nothing here changes gameplay
# when a session is not running: every default reproduces the offline game.

# Tree path of the session node a CLIENT game attaches to. Production uses
# the autoload at /root/Net; the two-peer test harness overrides it for its
# client-side game instance so both sides stay fully independent.
static var client_session_path:String="/root/Net"
