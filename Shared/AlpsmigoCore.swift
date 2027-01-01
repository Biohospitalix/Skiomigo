// Source: alpsmigo/core/apple/AlpsmigoCore.swift. Generated copies must stay identical.
import Foundation

enum AlpsmigoCore {
    static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    static func write<T: Encodable>(_ value: T, to url: URL, protection: Data.WritingOptions) throws {
        let data = try JSONEncoder().encode(value)
        try data.write(to: url, options: protection.union(.atomic))
    }
}
