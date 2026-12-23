import Foundation

/// Product barcodes: UPC-A, UPC-E, EAN-13, EAN-8 and GTIN-14.
public enum Barcode {
    /// The 13-digit form (EAN-8 stays 8), or nil if it isn't a valid product code.
    public static func normalize(_ raw: String) -> String? {
        let d = raw.filter { $0.isASCII && $0.isNumber }
        guard d.count == raw.trimmingCharacters(in: .whitespaces).filter({ $0 != " " && $0 != "-" }).count else { return nil }
        switch d.count {
        case 8:
            if isValid(d) { return d }
            return expandUPCE(d).flatMap { isValid($0) ? "0" + $0 : nil }
        case 12: return isValid(d) ? "0" + d : nil
        case 13: return isValid(d) ? d : nil
        case 14: return isValid(d) ? (d.hasPrefix("0") ? String(d.dropFirst()) : d) : nil
        default: return nil
        }
    }

    /// Scanners say when a code is UPC-E; its 8 digits can also pass as EAN-8.
    public static func normalizeUPCE(_ raw: String) -> String? {
        expandUPCE(raw.filter(\.isNumber)).flatMap { isValid($0) ? "0" + $0 : nil } ?? normalize(raw)
    }

    /// Same product, however many zeros the database puts in front.
    public static func same(_ a: String, _ b: String) -> Bool {
        let x = a.drop { $0 == "0" }, y = b.drop { $0 == "0" }
        return !x.isEmpty && x == y
    }

    /// Check digit: weights 3,1,3,1… from the right.
    static func isValid(_ d: String) -> Bool {
        let n = d.compactMap(\.wholeNumberValue)
        guard n.count == d.count, n.count >= 8, n.contains(where: { $0 != 0 }) else { return false }
        let sum = n.dropLast().reversed().enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10 == n.last
    }

    /// UPC-E squeezes out zeros; this puts them back (12-digit UPC-A).
    static func expandUPCE(_ d: String) -> String? {
        let c = Array(d)
        guard c.count == 8, c[0] == "0" || c[0] == "1" else { return nil }
        let x = c[1...6].map(String.init), body: String
        switch x[5] {
        case "0", "1", "2": body = x[0] + x[1] + x[5] + "0000" + x[2] + x[3] + x[4]
        case "3": body = x[0] + x[1] + x[2] + "00000" + x[3] + x[4]
        case "4": body = x[0] + x[1] + x[2] + x[3] + "00000" + x[4]
        default: body = x[0] + x[1] + x[2] + x[3] + x[4] + "0000" + x[5]
        }
        return String(c[0]) + body + String(c[7])
    }
}
