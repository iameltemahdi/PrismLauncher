import Foundation

struct ReleaseVersion: Comparable {
    let number: [Int]
    let prerelease: [String]

    init?(_ string: String) {
        let raw = string.hasPrefix("v") ? String(string.dropFirst()) : string
        guard !raw.isEmpty else { return nil }
        let readable = raw.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let components = readable.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let digits = components[0].split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(digits.count),
              digits.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              digits.compactMap({ Int($0) }).count == digits.count else { return nil }
        number = digits.compactMap { Int($0) } + Array(repeating: 0, count: 3 - digits.count)
        prerelease = components.count == 2 ? components[1].split(separator: ".").map(String.init) : []
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.number != rhs.number { return lhs.number.lexicographicallyPrecedes(rhs.number) }
        if lhs.prerelease.isEmpty != rhs.prerelease.isEmpty { return !lhs.prerelease.isEmpty }
        for (left, right) in zip(lhs.prerelease, rhs.prerelease) where left != right {
            switch (Int(left), Int(right)) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return left < right
            }
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }

    static func validRepository(_ repository: String) -> Bool {
        let pieces = repository.split(separator: "/", omittingEmptySubsequences: false)
        let owners = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        let names = owners.union(CharacterSet(charactersIn: "_."))
        guard pieces.count == 2, !pieces[0].isEmpty, !pieces[1].isEmpty,
              pieces[0].count <= 39, pieces[1].count <= 100, pieces[1] != ".", pieces[1] != ".." else { return false }
        return pieces[0].unicodeScalars.allSatisfy(owners.contains)
            && pieces[1].unicodeScalars.allSatisfy(names.contains)
    }
}
