// Smart reconnect, app side (v2.0.0). The VPN service restarts the cores itself when the network
// changes (ReconnectPolicy.kt); the app only follows the native state while it is open:
// "reconnecting" keeps the connected screen with a "Reconnecting…" line, and when the service is
// back to "connected" the exit IP and ping are measured again.

enum LinkEvent {
  /// nothing to do
  none,

  /// the service started restarting the cores on a new network
  reconnecting,

  /// the service finished a reconnect: refresh exit IP / ping
  reconnected,

  /// the tunnel is gone (stopped or failed)
  dropped,
}

/// Follows the native state reported every poll while the UI shows "connected".
class LinkWatcher {
  bool _reconnecting = false;
  int _reconnects = 0;

  bool get reconnecting => _reconnecting;

  void reset() {
    _reconnecting = false;
    _reconnects = 0;
  }

  /// [state] = native state, [reconnects] = reconnect counter of this session (may be null on
  /// older native code).
  LinkEvent onStatus(String? state, {int? reconnects}) {
    switch (state) {
      case 'idle':
      case 'error':
        _reconnecting = false;
        return LinkEvent.dropped;
      case 'reconnecting':
      case 'starting':
      case 'core':
        if (_reconnecting) return LinkEvent.none;
        _reconnecting = true;
        return LinkEvent.reconnecting;
      case 'connected':
        final grew = reconnects != null && reconnects > _reconnects;
        if (reconnects != null) _reconnects = reconnects;
        if (_reconnecting || grew) {
          _reconnecting = false;
          return LinkEvent.reconnected;
        }
        return LinkEvent.none;
      default:
        return LinkEvent.none;
    }
  }
}
