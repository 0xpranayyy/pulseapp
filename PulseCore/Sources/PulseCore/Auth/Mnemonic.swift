import Foundation
import Crypto
import P256K

/// Recovery phrases (BIP-39) and the Ethereum keys they hold (BIP-32/44).
///
/// Used only to link an account someone already has on Polymarket through a
/// wallet app: the phrase is checked word by word against the official list
/// and by its checksum, turned into a seed, and walked down
/// `m/44'/60'/0'/0/n` — the path every Ethereum wallet app uses — to the
/// account keys. Nothing here stores anything: the caller keeps one derived
/// private key (sealed, in the vault) and drops the phrase and seed, which
/// this type wipes from its own buffers as soon as it has used them.
public enum Mnemonic {
    /// Lengths a phrase can have: 128 to 256 bits of entropy.
    public static let validCounts: Set<Int> = [12, 15, 18, 21, 24]

    public enum Problem: Error, Equatable, Sendable {
        /// Not 12, 15, 18, 21 or 24 words.
        case wordCount(Int)
        /// Positions (from 0) of words that aren't on the list.
        case unknownWords([Int])
        /// Every word is real, but they don't form a phrase: one is wrong or
        /// out of order.
        case checksum
    }

    // MARK: Words

    private static let index: [String: Int] = {
        var map: [String: Int] = [:]
        map.reserveCapacity(englishWords.count)
        for (i, word) in englishWords.enumerated() { map[word] = i }
        return map
    }()

    /// Splits pasted or typed text into words: any whitespace, commas or
    /// numbering ("1. abandon 2. ability") between them, case ignored.
    public static func words(from input: String) -> [String] {
        input.lowercased()
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
    }

    public static func isWord(_ word: String) -> Bool { index[word] != nil }

    /// Up to `limit` list words starting with `prefix`, for the suggestion
    /// strip over the keyboard. The list is unique within four letters, so
    /// four letters always narrow it to one.
    public static func suggestions(for prefix: String, limit: Int = 4) -> [String] {
        let p = prefix.lowercased()
        guard !p.isEmpty else { return [] }
        var out: [String] = []
        for word in englishWords where word.hasPrefix(p) {
            out.append(word)
            if out.count == limit { break }
        }
        return out
    }

    /// Why `words` isn't a valid phrase, or `nil` when it is.
    public static func problem(with words: [String]) -> Problem? {
        guard validCounts.contains(words.count) else { return .wordCount(words.count) }
        let unknown = words.indices.filter { index[words[$0]] == nil }
        guard unknown.isEmpty else { return .unknownWords(unknown) }

        // 11 bits a word: the entropy, then a checksum of one bit per 32 of
        // entropy, which must match the start of the entropy's SHA-256.
        var bits: [Bool] = []
        bits.reserveCapacity(words.count * 11)
        for word in words {
            let value = index[word]!
            for shift in stride(from: 10, through: 0, by: -1) { bits.append((value >> shift) & 1 == 1) }
        }
        let checksumBits = words.count / 3
        let entropyBits = bits.count - checksumBits
        var entropy = [UInt8](repeating: 0, count: entropyBits / 8)
        for i in 0..<entropyBits where bits[i] { entropy[i / 8] |= 0x80 >> UInt8(i % 8) }
        let hash = Array(SHA256.hash(data: entropy))
        wipe(&entropy)
        for i in 0..<checksumBits {
            let expected = (hash[i / 8] & (0x80 >> UInt8(i % 8))) != 0
            if bits[entropyBits + i] != expected { return .checksum }
        }
        return nil
    }

    // MARK: Keys

    /// The 64-byte BIP-39 seed: PBKDF2-HMAC-SHA512 over the phrase, salted
    /// with "mnemonic" and the optional passphrase, 2048 rounds.
    public static func seed(words: [String], passphrase: String = "") throws -> [UInt8] {
        if let problem = problem(with: words) { throw problem }
        var password = Array(words.joined(separator: " ").decomposedStringWithCompatibilityMapping.utf8)
        let salt = Array(("mnemonic" + passphrase).decomposedStringWithCompatibilityMapping.utf8)
        defer { wipe(&password) }
        return pbkdf2SHA512(password: password, salt: salt, rounds: 2048)
    }

    /// The private key of Ethereum account `account` (`m/44'/60'/0'/0/account`).
    public static func ethereumPrivateKey(seed: [UInt8], account: UInt32) throws -> [UInt8] {
        var (key, chain) = try master(seed: seed)
        let hardened: UInt32 = 0x8000_0000
        for index in [44 | hardened, 60 | hardened, 0 | hardened, 0, account] {
            let next = try child(key: key, chain: chain, index: index)
            wipe(&key); wipe(&chain)
            (key, chain) = next
        }
        wipe(&chain)
        return key
    }

    /// Overwrites a buffer that held secret material. Best effort: Swift may
    /// have copied it, but the copies this type makes are wiped too.
    public static func wipe(_ bytes: inout [UInt8]) {
        for i in bytes.indices { bytes[i] = 0 }
    }

    // MARK: BIP-32

    private static func master(seed: [UInt8]) throws -> ([UInt8], [UInt8]) {
        let mac = Array(HMAC<SHA512>.authenticationCode(
            for: seed, using: SymmetricKey(data: Array("Bitcoin seed".utf8))
        ))
        let key = Array(mac[0..<32]), chain = Array(mac[32..<64])
        // Rejects zero or ≥ n, as BIP-32 requires.
        _ = try P256K.Signing.PrivateKey(dataRepresentation: key)
        return (key, chain)
    }

    private static func child(key: [UInt8], chain: [UInt8], index: UInt32) throws -> ([UInt8], [UInt8]) {
        var data: [UInt8]
        if index & 0x8000_0000 != 0 {
            data = [0] + key
        } else {
            let parent = try P256K.Signing.PrivateKey(dataRepresentation: key, format: .compressed)
            data = Array(parent.publicKey.dataRepresentation)
        }
        data += withUnsafeBytes(of: index.bigEndian, Array.init)
        defer { wipe(&data) }
        var mac = Array(HMAC<SHA512>.authenticationCode(for: data, using: SymmetricKey(data: chain)))
        defer { wipe(&mac) }
        // child = (IL + parent) mod n; throws if IL ≥ n or the sum is zero.
        let tweaked = try P256K.Signing.PrivateKey(dataRepresentation: key).add(Array(mac[0..<32]))
        return (Array(tweaked.dataRepresentation), Array(mac[32..<64]))
    }

    // MARK: PBKDF2

    private static func pbkdf2SHA512(password: [UInt8], salt: [UInt8], rounds: Int) -> [UInt8] {
        // 64 bytes is exactly one SHA-512 block, so one block index.
        let key = SymmetricKey(data: password)
        var u = Array(HMAC<SHA512>.authenticationCode(for: salt + [0, 0, 0, 1], using: key))
        var out = u
        for _ in 1..<rounds {
            u = Array(HMAC<SHA512>.authenticationCode(for: u, using: key))
            for i in out.indices { out[i] ^= u[i] }
        }
        wipe(&u)
        return out
    }
}
