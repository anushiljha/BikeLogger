/// Migration 2: each ride says how its motion is stored, so new rides can take less room.
enum Migration2 {
    static let sql = """
        -- Divide the numbers in motion_sample by this to get m/s² and radians per second.
        -- Rides from before this column have 1, because theirs were saved as measured.
        ALTER TABLE ride ADD COLUMN motion_scale INTEGER NOT NULL DEFAULT 1;
        """
}
