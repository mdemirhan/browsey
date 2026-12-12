// A movie embedded because the test targets have no resources.
import Foundation

public enum MovieFixtures {
    /// A one-frame QuickTime movie whose header says it was made 2020-02-03 04:05:06 UTC, with no creation date of its
    /// own in its metadata.
    public static let clip = Data(
        base64Encoded:
            "AAAAFGZ0eXBxdCAgAAACAHF0ICAAAAAId2lkZQAAADxtZGF0AAABswAQBwAAAbYQYFGCobYHgFoAAAG2UPAjfwAAAbZRYCN/AAABtlHwI38AAAG2UmAjfwAAAz5tb292AAAAbG12aGQAAAAA2l1MctpdTHIAAAPoAAAAyAABAAABAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAACqnRyYWsAAABcdGtoZAAAAAPaXUxy2l1McgAAAAEAAAAAAAAAyAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAEAAAABAAAAAAACRlZHRzAAAAHGVsc3QAAAAAAAAAAQAAAMgAAAAAAAEAAAAAAiJtZGlhAAAAIG1kaGQAAAAA2l1MctpdTHIAADIAAAAKAH//AAAAAAAtaGRscgAAAABtaGxydmlkZQAAAAAAAAAAAAAAAAxWaWRlb0hhbmRsZXIAAAHNbWluZgAAABR2bWhkAAAAAQAAAAAAAAAAAAAALGhkbHIAAAAAZGhscnVybCAAAAAAAAAAAAAAAAALRGF0YUhhbmRsZXIAAAAkZGluZgAAABxkcmVmAAAAAAAAAAEAAAAMdXJsIAAAAAEAAAFhc3RibAAAANVzdHNkAAAAAAAAAAEAAADFbXA0dgAAAAAAAAABAAAAAEZGTVAAAAIAAAACAAAQABAASAAAAEgAAAAAAAAAARJMYXZjNjMuMS4xMDIgbXBlZzQAAAAAAAAAAAAAAAAAABj//wAAAF9lc2RzAAAAAAOAgIBOAAEABICAgEAgEQAAAAADDUAAAAggBYCAgC4AAAGwAQAAAbWJEwAAAQAAAAEgAMSNiADNAIQCFGMAAAGyTGF2YzYzLjEuMTAyBoCAgAECAAAAEHBhc3AAAAABAAAAAQAAABhzdHRzAAAAAAAAAAEAAAAFAAACAAAAABRzdHNzAAAAAAAAAAEAAAABAAAAHHN0c2MAAAAAAAAAAQAAAAEAAAAFAAAAAQAAAChzdHN6AAAAAAAAAAAAAAAFAAAAFAAAAAgAAAAIAAAACAAAAAgAAAAUc3RjbwAAAAAAAAABAAAAJAAAACB1ZHRhAAAAGKlzd3IADFXETGF2ZjYzLjEuMTAy"
    )!

    /// `clip` with its header saying it was made at `date` (whole seconds, from 1904 to 2040): another movie of the same
    /// size with another date taken.
    public static func clip(madeAt date: Date) -> Data {
        var movie = clip
        let header = Data("mvhd".utf8)
        guard let found = movie.range(of: header) else { return movie }
        // After the box's name: a version and flags, then the creation and modification times, seconds since 1904.
        let seconds = UInt32(date.timeIntervalSince1970 + 2_082_844_800)
        let bytes = withUnsafeBytes(of: seconds.bigEndian) { Data($0) }
        movie.replaceSubrange((found.upperBound + 4)..<(found.upperBound + 8), with: bytes)
        movie.replaceSubrange((found.upperBound + 8)..<(found.upperBound + 12), with: bytes)
        return movie
    }
}
