import Foundation

/// Constants for names under icons: wrapped onto at most two lines, the second shortened in the middle like Finder
/// does (`ShortenedName`).
public enum IconLabel {
    public static let ellipsis = ShortenedName.ellipsis
    public static let lineCount = 2
    /// Fitted labels (and their lines and widths) each cache keeps, the least recently used let go first: more than a
    /// folder of ten thousand items needs. It was 4,000, which a large folder outgrew.
    public static let fittedLabelCacheMax = 60_000
}
