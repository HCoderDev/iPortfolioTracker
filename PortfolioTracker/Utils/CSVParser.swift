//
//  CSVParser.swift
//  PortfolioTracker
//

import Foundation

struct TabularFileLoadResult {
    let grid: [[String]]
    let sheetNames: [String]
    let selectedSheetName: String
}

enum TabularFileLoadError: LocalizedError {
    case readFailed(filename: String, underlying: Error)
    case unsupportedXls(filename: String)
    case emptyOrInvalidWorkbook(filename: String)
    case unreadableTextEncoding(filename: String)
    case emptyCSV(filename: String)

    var errorDescription: String? {
        switch self {
        case .readFailed(let filename, let underlying):
            return "Could not read '\(filename)': \(underlying.localizedDescription)"
        case .unsupportedXls:
            return "Legacy .xls binary files are not supported. Please save as .xlsx or .csv and try again."
        case .emptyOrInvalidWorkbook(let filename):
            return "Could not parse '\(filename)' or the worksheet is empty."
        case .unreadableTextEncoding(let filename):
            return "Could not decode '\(filename)' as UTF-8, ASCII, or Windows-1252 text."
        case .emptyCSV(let filename):
            return "'\(filename)' contains no importable rows."
        }
    }
}

struct CSVParser {
    /// Loads a `.csv`/`.txt` or `.xlsx` file from `url` into a 2D string grid with sheet metadata.
    static func loadTabularFile(from url: URL) throws -> TabularFileLoadResult {
        let filename = url.lastPathComponent
        let fileData: Data
        do {
            fileData = try Data(contentsOf: url)
        } catch {
            throw TabularFileLoadError.readFailed(filename: filename, underlying: error)
        }

        let ext = url.pathExtension.lowercased()
        if ext == "xlsx" || ext == "xls" {
            let sheetNames = XLSXParser.getSheetNames(data: fileData)
            let selectedSheet = sheetNames.first ?? ""
            let grid = XLSXParser.parse(data: fileData, sheetName: selectedSheet)
            guard !grid.isEmpty else {
                if ext == "xls" {
                    throw TabularFileLoadError.unsupportedXls(filename: filename)
                }
                throw TabularFileLoadError.emptyOrInvalidWorkbook(filename: filename)
            }
            return TabularFileLoadResult(grid: grid, sheetNames: sheetNames, selectedSheetName: selectedSheet)
        } else {
            guard let content = String(data: fileData, encoding: .utf8)
                ?? String(data: fileData, encoding: .ascii)
                ?? String(data: fileData, encoding: .windowsCP1252) else {
                throw TabularFileLoadError.unreadableTextEncoding(filename: filename)
            }
            let grid = parse(content: content)
            guard !grid.isEmpty else {
                throw TabularFileLoadError.emptyCSV(filename: filename)
            }
            return TabularFileLoadResult(grid: grid, sheetNames: [], selectedSheetName: "")
        }
    }

    /// Parses a CSV string into a 2D array of strings (`[[String]]`).
    /// Automatically detects delimiter (comma, semicolon, tab) if not specified.
    static func parse(content: String, delimiter: Character? = nil) -> [[String]] {
        let cleanContent = content.replacingOccurrences(of: "\u{FEFF}", with: "")
                                  .replacingOccurrences(of: "\r\n", with: "\n")
                                  .replacingOccurrences(of: "\r", with: "\n")
        
        let actualDelimiter = delimiter ?? detectDelimiter(in: cleanContent)
        
        var result: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var insideQuotes = false
        
        let scalarDelimiter = actualDelimiter.unicodeScalars.first!
        let quoteScalar = UnicodeScalar("\"")
        let newlineScalar = UnicodeScalar("\n")
        
        var index = cleanContent.unicodeScalars.startIndex
        let endIndex = cleanContent.unicodeScalars.endIndex
        
        while index < endIndex {
            let char = cleanContent.unicodeScalars[index]
            
            if insideQuotes {
                if char == quoteScalar {
                    let nextIndex = cleanContent.unicodeScalars.index(after: index)
                    if nextIndex < endIndex && cleanContent.unicodeScalars[nextIndex] == quoteScalar {
                        // Escaped quote ("")
                        currentField.append("\"")
                        index = nextIndex
                    } else {
                        // End of quoted field
                        insideQuotes = false
                    }
                } else {
                    currentField.append(Character(char))
                }
            } else {
                if char == quoteScalar {
                    insideQuotes = true
                } else if char == scalarDelimiter {
                    currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
                    currentField = ""
                } else if char == newlineScalar {
                    currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
                    if !currentRow.allSatisfy({ $0.isEmpty }) {
                        result.append(currentRow)
                    }
                    currentRow = []
                    currentField = ""
                } else {
                    currentField.append(Character(char))
                }
            }
            
            index = cleanContent.unicodeScalars.index(after: index)
        }
        
        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
            if !currentRow.allSatisfy({ $0.isEmpty }) {
                result.append(currentRow)
            }
        }
        
        return result
    }
    
    private static func detectDelimiter(in text: String) -> Character {
        let sampleLines = text.components(separatedBy: "\n").prefix(5)
        var commaCount = 0
        var semicolonCount = 0
        var tabCount = 0
        
        for line in sampleLines {
            commaCount += line.filter { $0 == "," }.count
            semicolonCount += line.filter { $0 == ";" }.count
            tabCount += line.filter { $0 == "\t" }.count
        }
        
        if tabCount > commaCount && tabCount > semicolonCount {
            return "\t"
        } else if semicolonCount > commaCount {
            return ";"
        } else {
            return ","
        }
    }
}
