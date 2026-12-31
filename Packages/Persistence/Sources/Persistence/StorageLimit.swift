/// How much room the rides may take on this phone, in bytes. The app as a whole stays under 5 GB.
public enum StorageLimit {
    /// About 130 hours of riding. Past it, the oldest rides give up their motion, which is nearly
    /// all of a ride, once your PC has them.
    public static let rides = 2_000_000_000
    /// About 325 hours. It only gets this far when they don't reach your PC, so they have to go
    /// there before a new ride can start.
    public static let unsent = 4_800_000_000
    /// An export is a second copy of every ride, so it only fits while they take half of the 5 GB.
    public static let export = 2_500_000_000
}
