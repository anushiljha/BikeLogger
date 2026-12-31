/// Migration 3: each ride says whether its motion is still on this phone, so that old rides can
/// make room and are never sent without it.
enum Migration3 {
    static let sql = """
        -- 1 once this ride's rows in motion_sample were deleted here. Your PC has them.
        ALTER TABLE ride ADD COLUMN motion_dropped INTEGER NOT NULL DEFAULT 0;
        """
}
