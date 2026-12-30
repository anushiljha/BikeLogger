/// Whether the Lock Screen card gets a new picture now. Each one costs battery, so it's one
/// every 3 seconds while you ride. While you're stopped, or have the app on screen, only the
/// save every 5 seconds brings one. The speed is in m/s.
public func cardNeedsRedraw(
    millisecondsSinceLast: Int, speed: Double?, appIsOnScreen: Bool, justSaved: Bool
) -> Bool {
    guard !appIsOnScreen, let speed, speed > RideTrack.moving else { return justSaved }
    // Fixes come about once a second, not exactly, so waiting for a full 3 would often take 4.
    return millisecondsSinceLast >= 2500
}
