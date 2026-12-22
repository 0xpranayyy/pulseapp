import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads an account's cash straight from Polygon: the pUSD its wallet holds.
///
/// This is the number polymarket.com shows as cash, and it needs no CLOB
/// credentials, so it is known as soon as the account's wallet is, even
/// while trading is still being set up or after setup failed. Public
/// nodes are tried in order; the first clear answer wins.
public struct ChainBalances: Sendable {
    public static let defaultEndpoints = [
        URL(string: "https://polygon-bor-rpc.publicnode.com")!,
        URL(string: "https://polygon.drpc.org")!
    ]

    private let endpoints: [URL]
    private let session: URLSession

    public init(endpoints: [URL] = Self.defaultEndpoints, session: URLSession = .shared) {
        self.endpoints = endpoints
        self.session = session
    }

    /// The pUSD `wallet` holds, in dollars.
    public func collateral(of wallet: String) async throws -> Double {
        try await tokenBalance(token: PolymarketContracts.collateralToken, holder: wallet)
    }

    /// An ERC-20 balance with six decimals, in whole units.
    public func tokenBalance(token: String, holder: String) async throws -> Double {
        guard let call = Self.balanceOfCall(holder: holder) else { throw APIError.invalidURL }
        var lastError: Error = APIError.unreachable
        for endpoint in endpoints {
            do {
                let hex = try await ethCall(endpoint: endpoint, to: token, data: call)
                guard let amount = Self.amount(fromHex: hex, decimals: 6) else {
                    throw APIError.decoding("balanceOf returned \(hex.prefix(80))")
                }
                return amount
            } catch let error as APIError where error == .cancelled {
                throw error
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// The trading approvals `wallet` is missing, read on-chain, as the
    /// calls that grant them. Empty when everything is in place; nil when
    /// no node answered clearly, so a caller never approves on a guess.
    public func missingApprovals(wallet: String) async -> [ContractCall]? {
        let requirements = TradingApprovals.requirements
        let answers: [Bool?] = await concurrentMap(requirements) { requirement in
            guard let data = requirement.checkCall(owner: wallet) else { return nil }
            for endpoint in endpoints {
                if let hex = try? await ethCall(endpoint: endpoint, to: requirement.token, data: data),
                   let satisfied = requirement.isSatisfied(byReply: hex) {
                    return satisfied
                }
            }
            return nil
        }
        guard !answers.contains(where: { $0 == nil }) else { return nil }
        return zip(requirements, answers).compactMap { $1 == true ? nil : $0.call }
    }

    private func ethCall(endpoint: URL, to: String, data: String) async throws -> String {
        struct Call: Encodable { let to: String; let data: String }
        struct Body: Encodable {
            let jsonrpc = "2.0", id = 1, method = "eth_call"
            let params: [Param]
        }
        enum Param: Encodable {
            case call(Call), tag(String)
            func encode(to encoder: Encoder) throws {
                var c = encoder.singleValueContainer()
                switch self {
                case .call(let v): try c.encode(v)
                case .tag(let v): try c.encode(v)
                }
            }
        }
        struct Reply: Decodable {
            struct Failure: Decodable { let message: String? }
            let result: String?
            let error: Failure?
        }

        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(params: [.call(Call(to: to, data: data)), .tag("latest")]))

        let (body, response): (Data, URLResponse)
        do {
            (body, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw APIError.cancelled
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw APIError.cancelled
            case .notConnectedToInternet, .dataNotAllowed: throw APIError.offline
            case .timedOut: throw APIError.timedOut
            default: throw APIError.unreachable
            }
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(status: http.statusCode, body: nil)
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: body) else {
            throw APIError.decoding("eth_call reply")
        }
        if let result = reply.result { return result }
        throw APIError.server(message: reply.error?.message ?? "The Polygon node returned no result.")
    }

    /// `balanceOf(holder)` calldata, or nil for a malformed address.
    static func balanceOfCall(holder: String) -> String? {
        let hex = holder.lowercased().hasPrefix("0x") ? String(holder.dropFirst(2)) : holder
        guard hex.count == 40, hex.allSatisfy(\.isHexDigit) else { return nil }
        return "0x70a08231" + String(repeating: "0", count: 24) + hex.lowercased()
    }

    /// A 256-bit hex word as a decimal amount. `"0x"` (an empty answer) is
    /// nil, not zero: an empty reply means the call didn't run.
    static func amount(fromHex hex: String, decimals: Int) -> Double? {
        let digits = hex.lowercased().hasPrefix("0x") ? hex.dropFirst(2) : Substring(hex)
        guard !digits.isEmpty, digits.count <= 64 else { return nil }
        var value = Decimal(0)
        for character in digits {
            guard let digit = character.hexDigitValue else { return nil }
            value = value * 16 + Decimal(digit)
        }
        var scale = Decimal(1)
        for _ in 0..<decimals { scale *= 10 }
        return NSDecimalNumber(decimal: value / scale).doubleValue
    }
}

extension ChainBalances {
    /// Keep the ERC-1155 quantity in exact base units through redemption.
    public func positionBalance(holder: String, tokenId: String) async throws -> Data {
        guard let owner = EIP712.encodeAddress(holder),
              let token = EIP712.encodeUInt256(decimalString: tokenId) else { throw APIError.invalidURL }
        let call = "0x00fdd58e" + (owner + token).hexString(prefixed: false)
        var lastError: Error = APIError.unreachable
        for endpoint in endpoints {
            do {
                let hex = try await ethCall(endpoint: endpoint, to: PolymarketContracts.positionManager, data: call)
                guard let word = Data(hexString: hex), word.count == 32 else {
                    throw APIError.decoding("Invalid position balance")
                }
                return word
            } catch APIError.cancelled {
                throw APIError.cancelled
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}

public enum AutoRedemption: Equatable, Sendable {
    case enabled, manual, partial

    init(ctf: Bool, manager: Bool) {
        self = ctf == manager ? (ctf ? .enabled : .manual) : .partial
    }

    public static func approvals(enabled: Bool) -> [ContractCall] {
        let c = PolymarketContracts.self
        return [c.conditionalTokens, c.positionManager].compactMap {
            ContractCall.setApprovalForAll(token: $0, operator: c.autoRedeemOperator, approved: enabled)
        }
    }

    static func decodeApproval(_ hex: String) -> Bool? {
        guard let word = Data(hexString: hex), word.count == 32, word.dropLast().allSatisfy({ $0 == 0 }),
              let flag = word.last, flag <= 1 else { return nil }
        return flag == 1
    }
}

extension ChainBalances {
    /// Read both ERC-1155 operator grants. Neither an RPC failure nor a
    /// partially approved wallet should be shown as a manual-only wallet.
    public func autoRedemption(holder: String) async throws -> AutoRedemption {
        let c = PolymarketContracts.self
        guard let owner = EIP712.encodeAddress(holder),
              let op = EIP712.encodeAddress(c.autoRedeemOperator) else { throw APIError.invalidURL }
        let data = "0xe985e9c5" + (owner + op).hexString(prefixed: false)
        var failure: Error = APIError.unreachable
        for endpoint in endpoints {
            do {
                async let ctf = ethCall(endpoint: endpoint, to: c.conditionalTokens, data: data)
                async let manager = ethCall(endpoint: endpoint, to: c.positionManager, data: data)
                let replies = try await (ctf, manager)
                guard let a = AutoRedemption.decodeApproval(replies.0),
                      let b = AutoRedemption.decodeApproval(replies.1) else {
                    throw APIError.decoding("Invalid operator status")
                }
                return AutoRedemption(ctf: a, manager: b)
            } catch APIError.cancelled {
                throw APIError.cancelled
            } catch { failure = error }
        }
        throw failure
    }
}
