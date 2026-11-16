//
//  JsonPathExtractor.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import Foundation

enum JsonPathExtractionError: LocalizedError {
    case invalidJsonData
    case pathNotFound(String)
    case invalidIndex(Int, String)
    case nullOrEmptyValue(String)
    case invalidPriceFormat(String)
    case nonPositivePrice(Double)
    case custom(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidJsonData:
            return "Response is not valid JSON."
        case .pathNotFound(let element):
            return "Path element '\(element)' was not found in the response."
        case .invalidIndex(let idx, let element):
            return "Index [\(idx)] for '\(element)' is out of bounds."
        case .nullOrEmptyValue(let path):
            return "Value at path '\(path)' is null or empty."
        case .invalidPriceFormat(let val):
            return "Price value '\(val)' cannot be converted to a valid number."
        case .nonPositivePrice(let val):
            return "Extracted price (\(val)) must be greater than zero."
        case .custom(let msg):
            return msg
        }
    }
}

struct JsonPathExtractor {
    
    // MARK: - Token Representation
    
    private enum PathToken {
        case key(String)
        case index(Int)
    }
    
    // MARK: - Path Tokenizer
    
    /// Parses a path string like `chart.result[0].meta.regularMarketPrice` or `data[0].nav` into tokens.
    private static func tokenize(path: String) -> [PathToken] {
        let clean = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        
        var tokens: [PathToken] = []
        let dotSegments = clean.components(separatedBy: ".")
        
        for segment in dotSegments {
            var currentKey = ""
            var i = segment.startIndex
            
            while i < segment.endIndex {
                let char = segment[i]
                if char == "[" {
                    if !currentKey.isEmpty {
                        tokens.append(.key(currentKey))
                        currentKey = ""
                    }
                    // Read index until ']'
                    var indexStr = ""
                    i = segment.index(after: i)
                    while i < segment.endIndex && segment[i] != "]" {
                        indexStr.append(segment[i])
                        i = segment.index(after: i)
                    }
                    if let idx = Int(indexStr.trimmingCharacters(in: .whitespaces)) {
                        tokens.append(.index(idx))
                    }
                } else if char != "]" {
                    currentKey.append(char)
                }
                if i < segment.endIndex {
                    i = segment.index(after: i)
                }
            }
            
            if !currentKey.isEmpty {
                tokens.append(.key(currentKey))
            }
        }
        
        return tokens
    }
    
    // MARK: - Traverse
    
    /// Traverses raw JSON object using tokenized path.
    static func resolveValue(at path: String, in jsonObject: Any) throws -> Any {
        let tokens = tokenize(path: path)
        guard !tokens.isEmpty else {
            throw JsonPathExtractionError.pathNotFound(path)
        }
        
        var current: Any = jsonObject
        
        for token in tokens {
            switch token {
            case .key(let key):
                if let dict = current as? [String: Any] {
                    guard let next = dict[key] else {
                        throw JsonPathExtractionError.pathNotFound(key)
                    }
                    current = next
                } else {
                    throw JsonPathExtractionError.pathNotFound(key)
                }
                
            case .index(let idx):
                if let array = current as? [Any] {
                    guard idx >= 0 && idx < array.count else {
                        throw JsonPathExtractionError.invalidIndex(idx, "array of size \(array.count)")
                    }
                    current = array[idx]
                } else {
                    throw JsonPathExtractionError.invalidIndex(idx, "non-array value")
                }
            }
        }
        
        return current
    }
    
    // MARK: - CMP Extraction
    
    /// Extracts and validates a positive CMP from JSON data.
    static func extractCMP(from jsonObject: Any, path: String) throws -> Double {
        guard !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw JsonPathExtractionError.custom("CMP JSON path is not configured.")
        }
        
        let rawVal = try resolveValue(at: path, in: jsonObject)
        let price = try parsePrice(rawVal)
        
        guard price > 0.0 else {
            throw JsonPathExtractionError.nonPositivePrice(price)
        }
        
        return price
    }
    
    private static func parsePrice(_ value: Any) throws -> Double {
        if let num = value as? NSNumber {
            return num.doubleValue
        }
        
        if let str = value as? String {
            let clean = str.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: "")
            if let d = Double(clean) {
                return d
            }
            throw JsonPathExtractionError.invalidPriceFormat(str)
        }
        
        throw JsonPathExtractionError.invalidPriceFormat("\(value)")
    }
    
    // MARK: - Date Extraction
    
    /// Extracts date and date string from JSON data.
    static func extractDate(
        from jsonObject: Any,
        path: String,
        configuredFormat: String? = nil
    ) -> (date: Date?, dateString: String?) {
        let cleanPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPath.isEmpty else {
            return (nil, nil)
        }
        
        guard let rawVal = try? resolveValue(at: cleanPath, in: jsonObject) else {
            return (nil, nil)
        }
        
        // 1. Numeric timestamp (Unix epoch)
        if let num = rawVal as? NSNumber {
            let ts = num.doubleValue
            let seconds = (ts > 100_000_000_000) ? (ts / 1000.0) : ts
            let date = Date(timeIntervalSince1970: seconds)
            return (date, formatDate(date))
        }
        
        // 2. String timestamp or formatted date string
        if let str = rawVal as? String {
            let cleanStr = str.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanStr.isEmpty else { return (nil, nil) }
            
            // Check if string is a numeric timestamp
            if let numTs = Double(cleanStr), numTs > 10_000_000 {
                let seconds = (numTs > 100_000_000_000) ? (numTs / 1000.0) : numTs
                let date = Date(timeIntervalSince1970: seconds)
                return (date, formatDate(date))
            }
            
            // Check configured format first
            if let fmt = configuredFormat?.trimmingCharacters(in: .whitespacesAndNewlines), !fmt.isEmpty {
                let df = DateFormatter()
                df.dateFormat = fmt
                df.locale = Locale(identifier: "en_US_POSIX")
                df.timeZone = TimeZone(secondsFromGMT: 0)
                if let parsed = df.date(from: cleanStr) {
                    return (parsed, cleanStr)
                }
            }
            
            // Try standard common date formats
            let commonFormats = [
                "dd-MM-yyyy",
                "yyyy-MM-dd",
                "yyyy-MM-dd'T'HH:mm:ssZ",
                "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
                "dd/MM/yyyy",
                "MM/dd/yyyy",
                "d-MMM-yyyy",
                "dd-MMM-yyyy"
            ]
            
            for fmt in commonFormats {
                let df = DateFormatter()
                df.dateFormat = fmt
                df.locale = Locale(identifier: "en_US_POSIX")
                df.timeZone = TimeZone(secondsFromGMT: 0)
                if let parsed = df.date(from: cleanStr) {
                    return (parsed, cleanStr)
                }
            }
            
            // Return raw string even if date object couldn't be constructed
            return (nil, cleanStr)
        }
        
        return (nil, nil)
    }
    
    // MARK: - Currency Extraction
    
    /// Extracts currency string from JSON data.
    static func extractCurrency(from jsonObject: Any, path: String) -> String? {
        let cleanPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPath.isEmpty else { return nil }
        
        guard let rawVal = try? resolveValue(at: cleanPath, in: jsonObject) else {
            return nil
        }
        
        if let str = rawVal as? String {
            let clean = str.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return clean.isEmpty ? nil : clean
        }
        
        return nil
    }
    
    private static func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
