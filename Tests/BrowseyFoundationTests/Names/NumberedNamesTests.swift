// Tests of addNumberToName, against the number-names golden, and of how a number is written in a name
import BrowseyTestSupport
import Testing

@testable import BrowseyFoundation

struct NumberedNamesTests {
    struct NumberInput: Codable, Sendable {
        let name: String
        let isFolder: Bool
        let separator: String
        let number: Int
    }

    struct NumberOutput: Codable, Equatable, Sendable {
        let name: String
        let keptStemLength: Int
        let stemLength: Int
    }

    @Test func addNumberToNameMatchesTheGoldenFile() throws {
        let cases: [GoldenCase<NumberInput, NumberOutput>] = try Golden.load(suite: "number-names")
        #expect(cases.count >= 200)
        Golden.expectMatches(cases) {
            let numbered = NumberedNames.addNumberToName(
                $0.name, isFolder: $0.isFolder, separator: $0.separator, number: $0.number)
            return NumberOutput(
                name: numbered.name, keptStemLength: numbered.keptStemLength, stemLength: numbered.stemLength)
        }
    }

    @Test func integerTextWritesNumbersInFullBelow1e21ThenWithAnExponent() {
        #expect(JSText.integerText(1e21) == "1e+21")
        #expect(JSText.integerText(1.2345678901234568e20) == "123456789012345680000")
    }
}
