import Foundation

/// Evaluates OBD-II byte formulas such as `(A*256+B)/4`, `AH*0.75-48`, or `signed16(BB*256+BC)*0.00610352`.
/// Byte variables follow the PulseOBD convention:
/// A..Z = bytes[0..25], AA..AZ = bytes[26..51], BA..BZ = bytes[52..77].
enum FormulaEvaluator {
    enum EvalError: LocalizedError {
        case empty
        case unexpectedToken(String)
        case unexpectedEnd
        case missingParen
        case unknownIdentifier(String)
        case invalidByteIndex(String)
        case divisionByZero
        case wrongArgumentCount(String, Int)

        var errorDescription: String? {
            switch self {
            case .empty: return "Formula is empty"
            case .unexpectedToken(let t): return "Unexpected token '\(t)'"
            case .unexpectedEnd: return "Unexpected end of formula"
            case .missingParen: return "Missing closing parenthesis"
            case .unknownIdentifier(let id): return "Unknown identifier '\(id)'"
            case .invalidByteIndex(let id): return "Byte '\(id)' not present in reply"
            case .divisionByZero: return "Division by zero"
            case .wrongArgumentCount(let fn, let expected): return "\(fn) expects \(expected) argument(s)"
            }
        }
    }

    static func evaluate(_ expression: String, bytes: [UInt8]) throws -> Double {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw EvalError.empty }
        let tokens = try tokenize(trimmed)
        var parser = Parser(tokens: tokens, bytes: bytes)
        let value = try parser.parseExpression()
        if parser.hasNext {
            throw EvalError.unexpectedToken(parser.peekDescription)
        }
        return value
    }

    /// Maps byte variable names (`A`..`Z`, `AA`..`AZ`, `BA`..`BZ`) to 0-based byte indices.
    static func byteIndex(for name: String) -> Int? {
        let upper = name.uppercased()
        let chars = Array(upper.unicodeScalars)
        let aVal = Int(UnicodeScalar("A").value)
        if chars.count == 1 {
            let idx = Int(chars[0].value) - aVal
            return (0..<26).contains(idx) ? idx : nil
        }
        if chars.count == 2 {
            let hi = Int(chars[0].value) - aVal
            let lo = Int(chars[1].value) - aVal
            guard (0..<26).contains(hi), (0..<26).contains(lo) else { return nil }
            return (hi + 1) * 26 + lo
        }
        return nil
    }

    private enum Token: CustomStringConvertible {
        case number(Double)
        case identifier(String)
        case op(String)
        case lparen
        case rparen
        case comma

        var description: String {
            switch self {
            case .number(let v): return "\(v)"
            case .identifier(let s): return s
            case .op(let s): return s
            case .lparen: return "("
            case .rparen: return ")"
            case .comma: return ","
            }
        }
    }

    private static func tokenize(_ input: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }
            if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                let start = i
                var hasDot = (c == ".")
                i += 1
                while i < chars.count {
                    let ch = chars[i]
                    if ch.isNumber {
                        i += 1
                    } else if ch == "." && !hasDot {
                        hasDot = true
                        i += 1
                    } else {
                        break
                    }
                }
                let str = String(chars[start..<i])
                guard let val = Double(str) else { throw EvalError.unexpectedToken(str) }
                tokens.append(.number(val))
                continue
            }
            if c.isLetter || c == "_" {
                let start = i
                i += 1
                while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") {
                    i += 1
                }
                tokens.append(.identifier(String(chars[start..<i])))
                continue
            }
            if c == "(" { tokens.append(.lparen); i += 1; continue }
            if c == ")" { tokens.append(.rparen); i += 1; continue }
            if c == "," { tokens.append(.comma); i += 1; continue }

            // Two-char operators
            if i + 1 < chars.count {
                let two = String([c, chars[i + 1]])
                if ["<=", ">=", "==", "!=", "&&", "||"].contains(two) {
                    tokens.append(.op(two))
                    i += 2
                    continue
                }
            }
            if "+-*/%<>!&|".contains(c) {
                tokens.append(.op(String(c)))
                i += 1
                continue
            }
            throw EvalError.unexpectedToken(String(c))
        }
        return tokens
    }

    private struct Parser {
        let tokens: [Token]
        let bytes: [UInt8]
        var pos = 0

        var hasNext: Bool { pos < tokens.count }
        var peekDescription: String { hasNext ? tokens[pos].description : "EOF" }

        private func peek() -> Token? { hasNext ? tokens[pos] : nil }
        private mutating func advance() -> Token? {
            guard hasNext else { return nil }
            let t = tokens[pos]
            pos += 1
            return t
        }

        private mutating func matchOp(_ ops: String...) -> String? {
            guard case .op(let s) = peek(), ops.contains(s) else { return nil }
            pos += 1
            return s
        }

        mutating func parseExpression() throws -> Double {
            try parseOr()
        }

        private mutating func parseOr() throws -> Double {
            var left = try parseAnd()
            while matchOp("||") != nil {
                let right = try parseAnd()
                left = (left != 0 || right != 0) ? 1 : 0
            }
            return left
        }

        private mutating func parseAnd() throws -> Double {
            var left = try parseComparison()
            while matchOp("&&") != nil {
                let right = try parseComparison()
                left = (left != 0 && right != 0) ? 1 : 0
            }
            return left
        }

        private mutating func parseComparison() throws -> Double {
            var left = try parseAddSub()
            while let op = matchOp("<", "<=", ">", ">=", "==", "!=") {
                let right = try parseAddSub()
                switch op {
                case "<": left = left < right ? 1 : 0
                case "<=": left = left <= right ? 1 : 0
                case ">": left = left > right ? 1 : 0
                case ">=": left = left >= right ? 1 : 0
                case "==": left = abs(left - right) < 1e-9 ? 1 : 0
                case "!=": left = abs(left - right) >= 1e-9 ? 1 : 0
                default: break
                }
            }
            return left
        }

        private mutating func parseAddSub() throws -> Double {
            var left = try parseMulDiv()
            while let op = matchOp("+", "-") {
                let right = try parseMulDiv()
                left = op == "+" ? left + right : left - right
            }
            return left
        }

        private mutating func parseMulDiv() throws -> Double {
            var left = try parseUnary()
            while let op = matchOp("*", "/", "%") {
                let right = try parseUnary()
                switch op {
                case "*": left *= right
                case "/":
                    guard right != 0 else { throw EvalError.divisionByZero }
                    left /= right
                case "%":
                    guard right != 0 else { throw EvalError.divisionByZero }
                    left = left.truncatingRemainder(dividingBy: right)
                default: break
                }
            }
            return left
        }

        private mutating func parseUnary() throws -> Double {
            if let op = matchOp("-", "+", "!") {
                let v = try parseUnary()
                switch op {
                case "-": return -v
                case "+": return v
                case "!": return v == 0 ? 1 : 0
                default: return v
                }
            }
            return try parsePrimary()
        }

        private mutating func parsePrimary() throws -> Double {
            guard let token = advance() else { throw EvalError.unexpectedEnd }
            switch token {
            case .number(let v):
                return v
            case .lparen:
                let val = try parseExpression()
                guard case .rparen = advance() else { throw EvalError.missingParen }
                return val
            case .identifier(let name):
                if case .lparen = peek() {
                    _ = advance()
                    var args: [Double] = []
                    if case .rparen = peek() {
                        _ = advance()
                    } else {
                        while true {
                            args.append(try parseExpression())
                            if case .comma = peek() {
                                _ = advance()
                            } else {
                                break
                            }
                        }
                        guard case .rparen = advance() else { throw EvalError.missingParen }
                    }
                    return try callFunction(name.lowercased(), args: args)
                }
                if let idx = FormulaEvaluator.byteIndex(for: name) {
                    guard idx < bytes.count else { throw EvalError.invalidByteIndex(name) }
                    return Double(bytes[idx])
                }
                throw EvalError.unknownIdentifier(name)
            default:
                throw EvalError.unexpectedToken(token.description)
            }
        }

        private func callFunction(_ fn: String, args: [Double]) throws -> Double {
            switch fn {
            case "signed":
                guard args.count == 1 else { throw EvalError.wrongArgumentCount(fn, 1) }
                let raw = Int(args[0].rounded()) & 0xFF
                return Double(raw >= 128 ? raw - 256 : raw)
            case "signed16":
                guard args.count == 1 else { throw EvalError.wrongArgumentCount(fn, 1) }
                let raw = Int(args[0].rounded()) & 0xFFFF
                return Double(raw >= 32768 ? raw - 65536 : raw)
            case "bit":
                guard args.count == 2 else { throw EvalError.wrongArgumentCount(fn, 2) }
                let val = Int(args[0].rounded())
                let bitIndex = Int(args[1].rounded())
                guard (0..<32).contains(bitIndex) else { return 0 }
                return ((val >> bitIndex) & 1) == 1 ? 1 : 0
            case "min":
                guard args.count == 2 else { throw EvalError.wrongArgumentCount(fn, 2) }
                return Swift.min(args[0], args[1])
            case "max":
                guard args.count == 2 else { throw EvalError.wrongArgumentCount(fn, 2) }
                return Swift.max(args[0], args[1])
            case "abs":
                guard args.count == 1 else { throw EvalError.wrongArgumentCount(fn, 1) }
                return Swift.abs(args[0])
            case "round":
                guard args.count == 1 else { throw EvalError.wrongArgumentCount(fn, 1) }
                return args[0].rounded()
            case "floor":
                guard args.count == 1 else { throw EvalError.wrongArgumentCount(fn, 1) }
                return Foundation.floor(args[0])
            case "ceil":
                guard args.count == 1 else { throw EvalError.wrongArgumentCount(fn, 1) }
                return Foundation.ceil(args[0])
            case "sqrt":
                guard args.count == 1 else { throw EvalError.wrongArgumentCount(fn, 1) }
                return Foundation.sqrt(Swift.max(0, args[0]))
            case "if":
                guard args.count == 3 else { throw EvalError.wrongArgumentCount(fn, 3) }
                return args[0] != 0 ? args[1] : args[2]
            default:
                throw EvalError.unknownIdentifier(fn)
            }
        }
    }
}
