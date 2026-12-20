import XCTest
import Crypto
@testable import PulseCore

final class MnemonicTests: XCTestCase {
    private let abandon = Array(repeating: "abandon", count: 11) + ["about"]

    private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    func testWordListIsTheOfficialOne() {
        XCTAssertEqual(Mnemonic.englishWords.count, 2048)
        XCTAssertEqual(Mnemonic.englishWords.first, "abandon")
        XCTAssertEqual(Mnemonic.englishWords.last, "zoo")
        let file = Mnemonic.englishWords.joined(separator: "\n") + "\n"
        let digest = SHA256.hash(data: Data(file.utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda")
    }

    func testPastedTextBecomesWords() {
        XCTAssertEqual(Mnemonic.words(from: "1. Abandon\n2. ability,  3) able"), ["abandon", "ability", "able"])
    }

    func testProblems() {
        XCTAssertNil(Mnemonic.problem(with: abandon))
        XCTAssertEqual(Mnemonic.problem(with: Array(abandon.prefix(11))), .wordCount(11))
        XCTAssertEqual(Mnemonic.problem(with: Array(repeating: "abandon", count: 12)), .checksum)
        var typo = abandon
        typo[3] = "abandn"
        XCTAssertEqual(Mnemonic.problem(with: typo), .unknownWords([3]))
        XCTAssertNil(Mnemonic.problem(with: "legal winner thank year wave sausage worth useful legal winner thank yellow".split(separator: " ").map(String.init)))
        XCTAssertNil(Mnemonic.problem(with: Array(repeating: "zoo", count: 23) + ["vote"]))
    }

    func testSuggestions() {
        XCTAssertEqual(Mnemonic.suggestions(for: "aban"), ["abandon"])
        XCTAssertEqual(Mnemonic.suggestions(for: "zo"), ["zone", "zoo"])
        XCTAssertTrue(Mnemonic.suggestions(for: "").isEmpty)
    }

    // Official BIP-39 vectors (passphrase "TREZOR").
    func testSeedVectors() throws {
        XCTAssertEqual(hex(try Mnemonic.seed(words: abandon, passphrase: "TREZOR")),
                       "c55257c360c07c72029aebc1b53c05ed0362ada38ead3e3e9efa3708e53495531f09a6987599d18264c1e1c92f2cf141630c7a3c4ab7c81b2f001698e7463b04")
        let legal = "legal winner thank year wave sausage worth useful legal winner thank yellow".split(separator: " ").map(String.init)
        XCTAssertEqual(hex(try Mnemonic.seed(words: legal, passphrase: "TREZOR")),
                       "2e8905819b8723fe2c1d161860e5ee1830318dbf49a83bd451cfb8440c28bd6fa457fe1296106559a3c80937a1c1069be3a3a5bd381ee6260e8d9739fce1f607")
    }

    func testInvalidPhraseHasNoSeed() {
        XCTAssertThrowsError(try Mnemonic.seed(words: Array(repeating: "abandon", count: 12)))
    }

    /// The well-known first Ethereum account of the "abandon … about" phrase,
    /// as MetaMask and every other wallet app derive it.
    func testEthereumAccountZero() async throws {
        let seed = try Mnemonic.seed(words: abandon)
        let key = try Mnemonic.ethereumPrivateKey(seed: seed, account: 0)
        XCTAssertEqual(hex(key), "1ab42cc412b618bdea3a599e3c9bae199ebf030895b039e9db1e30dafb12b727")
        let address = try await PrivateKeySigner(privateKeyHex: "0x" + hex(key)).address
        XCTAssertEqual(address.lowercased(), "0x9858effd232b4033e47d90003d41ec34ecaeda94")
    }

    func testWipe() {
        var bytes: [UInt8] = [1, 2, 3]
        Mnemonic.wipe(&bytes)
        XCTAssertEqual(bytes, [0, 0, 0])
    }
}
