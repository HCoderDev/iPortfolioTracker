//
//  XLSXWriter.swift
//  PortfolioTracker
//
//  Lightweight, dependency-free OOXML (.xlsx) workbook writer using zlib.
//  Generates standard multi-sheet Excel workbooks compatible with Excel,
//  Apple Numbers, Google Sheets, pandas/openpyxl, and XLSXParser.
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers
import zlib

extension UTType {
    static var xlsxSpreadsheet: UTType {
        UTType(filenameExtension: "xlsx")
            ?? UTType(mimeType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
            ?? .data
    }
}

struct XLSXDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.xlsxSpreadsheet, .data] }

    let data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum XLSXCellValue {
    case string(String)
    case number(Double)
    case currency(Double)
    case empty
}

struct XLSXWorksheetSpec {
    let name: String
    let rows: [[XLSXCellValue]]
    let columnWidths: [Double]?
    let hasHeaderRow: Bool

    init(
        name: String,
        rows: [[XLSXCellValue]],
        columnWidths: [Double]? = nil,
        hasHeaderRow: Bool = true
    ) {
        self.name = name
        self.rows = rows
        self.columnWidths = columnWidths
        self.hasHeaderRow = hasHeaderRow
    }
}

enum XLSXWriter {

    /// Generates raw `.xlsx` binary archive bytes containing all requested worksheets.
    static func generateWorkbook(sheets: [XLSXWorksheetSpec]) -> Data? {
        let nonEmptySheets = sheets.isEmpty
            ? [XLSXWorksheetSpec(name: "Sheet1", rows: [[.empty]], hasHeaderRow: false)]
            : sheets

        // Deduplicate & sanitize Excel tab names (max 31 chars, no []:*?/\ chars)
        var usedNames = Set<String>()
        var sanitizedSheets: [XLSXWorksheetSpec] = []
        for (idx, sheet) in nonEmptySheets.enumerated() {
            let safeName = uniqueSheetName(sheet.name, index: idx, used: &usedNames)
            sanitizedSheets.append(
                XLSXWorksheetSpec(
                    name: safeName,
                    rows: sheet.rows,
                    columnWidths: sheet.columnWidths,
                    hasHeaderRow: sheet.hasHeaderRow
                )
            )
        }

        // Collect deduplicated shared strings so Excel / XLSXParser both read effortlessly
        var sharedStrings: [String] = []
        var sharedStringIndex: [String: Int] = [:]
        func intern(_ value: String) -> Int {
            if let existing = sharedStringIndex[value] {
                return existing
            }
            let idx = sharedStrings.count
            sharedStrings.append(value)
            sharedStringIndex[value] = idx
            return idx
        }

        for sheet in sanitizedSheets {
            for row in sheet.rows {
                for cell in row {
                    if case .string(let s) = cell {
                        _ = intern(s)
                    }
                }
            }
        }

        var zipEntries: [(path: String, data: Data)] = []

        zipEntries.append(("[Content_Types].xml", Data(contentTypesXML(sheetCount: sanitizedSheets.count).utf8)))
        zipEntries.append(("_rels/.rels", Data(rootRelsXML().utf8)))
        zipEntries.append(("xl/workbook.xml", Data(workbookXML(sheets: sanitizedSheets).utf8)))
        zipEntries.append(("xl/_rels/workbook.xml.rels", Data(workbookRelsXML(sheetCount: sanitizedSheets.count).utf8)))
        zipEntries.append(("xl/styles.xml", Data(stylesXML().utf8)))
        zipEntries.append(("xl/sharedStrings.xml", Data(sharedStringsXML(strings: sharedStrings).utf8)))

        for (idx, sheet) in sanitizedSheets.enumerated() {
            let xml = worksheetXML(sheet: sheet, sharedStringIndex: sharedStringIndex)
            zipEntries.append(("xl/worksheets/sheet\(idx + 1).xml", Data(xml.utf8)))
        }

        return buildZipArchive(entries: zipEntries)
    }

    // MARK: - OOXML Generators

    private static func uniqueSheetName(_ raw: String, index: Int, used: inout Set<String>) -> String {
        let invalid = CharacterSet(charactersIn: "[]:*?/\\")
        var cleaned = raw.components(separatedBy: invalid).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { cleaned = "Sheet\(index + 1)" }
        if cleaned.count > 31 { cleaned = String(cleaned.prefix(31)) }

        var candidate = cleaned
        var suffix = 2
        while used.contains(candidate.lowercased()) {
            let tag = " (\(suffix))"
            let baseMax = max(1, 31 - tag.count)
            candidate = String(cleaned.prefix(baseMax)) + tag
            suffix += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }

    private static func contentTypesXML(sheetCount: Int) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
            <Default Extension="xml" ContentType="application/xml"/>
            <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
            <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
            <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
        """
        for i in 1...sheetCount {
            xml += "\n    <Override PartName=\"/xl/worksheets/sheet\(i).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        }
        xml += "\n</Types>"
        return xml
    }

    private static func rootRelsXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
    }

    private static func workbookXML(sheets: [XLSXWorksheetSpec]) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
            <sheets>
        """
        for (idx, sheet) in sheets.enumerated() {
            let escapedName = escapeXML(sheet.name)
            xml += "\n        <sheet name=\"\(escapedName)\" sheetId=\"\(idx + 1)\" r:id=\"rId\(idx + 1)\"/>"
        }
        xml += """
        
            </sheets>
        </workbook>
        """
        return xml
    }

    private static func workbookRelsXML(sheetCount: Int) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        """
        for i in 1...sheetCount {
            xml += "\n    <Relationship Id=\"rId\(i)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(i).xml\"/>"
        }
        xml += "\n    <Relationship Id=\"rId\(sheetCount + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
        xml += "\n    <Relationship Id=\"rId\(sheetCount + 2)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/>"
        xml += "\n</Relationships>"
        return xml
    }

    private static func stylesXML() -> String {
        // Style indices:
        // 0 = Normal text/number
        // 1 = Bold Header with subtle fill
        // 2 = Currency / 2-decimal formatted number (#,##0.00)
        // 3 = Bold 2-decimal number
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
            <numFmts count="1">
                <numFmt numFmtId="164" formatCode="#,##0.00"/>
            </numFmts>
            <fonts count="2">
                <font><sz val="11"/><name val="Calibri"/></font>
                <font><b/><sz val="11"/><name val="Calibri"/><color rgb="FF1F2937"/></font>
            </fonts>
            <fills count="3">
                <fill><patternFill patternType="none"/></fill>
                <fill><patternFill patternType="gray125"/></fill>
                <fill><patternFill patternType="solid"><fgColor rgb="FFE8EEF7"/></patternFill></fill>
            </fills>
            <borders count="1">
                <border><left/><right/><top/><bottom/><diagonal/></border>
            </borders>
            <cellStyleXfs count="1">
                <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
            </cellStyleXfs>
            <cellXfs count="4">
                <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
                <xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
                <xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
                <xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>
            </cellXfs>
            <cellStyles count="1">
                <cellStyle name="Normal" xfId="0" builtinId="0"/>
            </cellStyles>
        </styleSheet>
        """
    }

    private static func sharedStringsXML(strings: [String]) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="\(strings.count)" uniqueCount="\(strings.count)">
        """
        for s in strings {
            xml += "\n    <si><t xml:space=\"preserve\">\(escapeXML(s))</t></si>"
        }
        xml += "\n</sst>"
        return xml
    }

    private static func worksheetXML(sheet: XLSXWorksheetSpec, sharedStringIndex: [String: Int]) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        """

        if let widths = sheet.columnWidths, !widths.isEmpty {
            xml += "\n    <cols>"
            for (idx, w) in widths.enumerated() {
                let colNum = idx + 1
                xml += "\n        <col min=\"\(colNum)\" max=\"\(colNum)\" width=\"\(String(format: "%.1f", w))\" customWidth=\"1\"/>"
            }
            xml += "\n    </cols>"
        }

        xml += "\n    <sheetData>"
        for (rowIdx, row) in sheet.rows.enumerated() {
            let excelRow = rowIdx + 1
            let isHeader = sheet.hasHeaderRow && rowIdx == 0
            xml += "\n        <row r=\"\(excelRow)\">"
            for (colIdx, cell) in row.enumerated() {
                let ref = "\(columnLetter(for: colIdx))\(excelRow)"
                switch cell {
                case .empty:
                    continue
                case .string(let s):
                    if let sIdx = sharedStringIndex[s] {
                        let styleAttr = isHeader ? " s=\"1\"" : ""
                        xml += "<c r=\"\(ref)\" t=\"s\"\(styleAttr)><v>\(sIdx)</v></c>"
                    }
                case .number(let n):
                    guard n.isFinite else { continue }
                    let styleAttr = isHeader ? " s=\"1\"" : ""
                    xml += "<c r=\"\(ref)\"\(styleAttr)><v>\(formatNumericValue(n))</v></c>"
                case .currency(let c):
                    guard c.isFinite else { continue }
                    let styleIdx = isHeader ? 3 : 2
                    xml += "<c r=\"\(ref)\" s=\"\(styleIdx)\"><v>\(String(format: "%.2f", c))</v></c>"
                }
            }
            xml += "</row>"
        }
        xml += "\n    </sheetData>\n</worksheet>"
        return xml
    }

    private static func formatNumericValue(_ value: Double) -> String {
        if abs(value.rounded() - value) < 1e-9 && abs(value) < 1e12 {
            return String(format: "%.0f", value.rounded())
        }
        return String(value)
    }

    private static func columnLetter(for zeroBasedIndex: Int) -> String {
        var idx = zeroBasedIndex
        var result = ""
        repeat {
            let remainder = idx % 26
            if let scalar = UnicodeScalar(65 + remainder) {
                result = String(Character(scalar)) + result
            }
            idx = (idx / 26) - 1
        } while idx >= 0
        return result
    }

    private static func escapeXML(_ value: String) -> String {
        var escaped = String(value.unicodeScalars.filter { scalar in
            // Strip illegal XML 1.0 control characters while preserving tab, CR, LF
            let v = scalar.value
            return v == 0x09 || v == 0x0A || v == 0x0D || v >= 0x20
        }.map { Character($0) })
        escaped = escaped.replacingOccurrences(of: "&", with: "&amp;")
        escaped = escaped.replacingOccurrences(of: "<", with: "&lt;")
        escaped = escaped.replacingOccurrences(of: ">", with: "&gt;")
        escaped = escaped.replacingOccurrences(of: "\"", with: "&quot;")
        escaped = escaped.replacingOccurrences(of: "'", with: "&apos;")
        return escaped
    }

    // MARK: - Standard ZIP Archive Writer (Deflate via zlib)

    private static func buildZipArchive(entries: [(path: String, data: Data)]) -> Data {
        var output = Data()
        var centralDirectory = Data()

        let (dosTime, dosDate) = currentDOSTimeAndDate()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let uncompressed = entry.data
            let crc = crc32Checksum(uncompressed)

            var compressionMethod: UInt16 = 0
            var payload = uncompressed
            if let deflated = rawDeflate(uncompressed), deflated.count < uncompressed.count {
                compressionMethod = 8
                payload = deflated
            }

            let localHeaderOffset = UInt32(output.count)

            // Local File Header (30 bytes + filename)
            output.appendLE(UInt32(0x04034B50))
            output.appendLE(UInt16(20)) // Version needed to extract (2.0)
            output.appendLE(UInt16(0x0800)) // UTF-8 filename flag
            output.appendLE(compressionMethod)
            output.appendLE(dosTime)
            output.appendLE(dosDate)
            output.appendLE(crc)
            output.appendLE(UInt32(payload.count))
            output.appendLE(UInt32(uncompressed.count))
            output.appendLE(UInt16(nameData.count))
            output.appendLE(UInt16(0)) // Extra field length
            output.append(nameData)
            output.append(payload)

            // Central Directory Header (46 bytes + filename)
            centralDirectory.appendLE(UInt32(0x02014B50))
            centralDirectory.appendLE(UInt16(20)) // Version made by
            centralDirectory.appendLE(UInt16(20)) // Version needed
            centralDirectory.appendLE(UInt16(0x0800)) // UTF-8 filename flag
            centralDirectory.appendLE(compressionMethod)
            centralDirectory.appendLE(dosTime)
            centralDirectory.appendLE(dosDate)
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(UInt32(payload.count))
            centralDirectory.appendLE(UInt32(uncompressed.count))
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0)) // Extra
            centralDirectory.appendLE(UInt16(0)) // Comment
            centralDirectory.appendLE(UInt16(0)) // Disk number start
            centralDirectory.appendLE(UInt16(0)) // Internal attrs
            centralDirectory.appendLE(UInt32(0)) // External attrs
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let centralDirOffset = UInt32(output.count)
        let centralDirSize = UInt32(centralDirectory.count)
        let entryCount = UInt16(entries.count)

        output.append(centralDirectory)

        // End of Central Directory Record (22 bytes)
        output.appendLE(UInt32(0x06054B50))
        output.appendLE(UInt16(0)) // Disk number
        output.appendLE(UInt16(0)) // Central dir disk
        output.appendLE(entryCount)
        output.appendLE(entryCount)
        output.appendLE(centralDirSize)
        output.appendLE(centralDirOffset)
        output.appendLE(UInt16(0)) // ZIP file comment length

        return output
    }

    private static func crc32Checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { rawBuffer -> UInt32 in
            guard let base = rawBuffer.baseAddress else { return 0 }
            let result = zlib.crc32(0, base.assumingMemoryBound(to: Bytef.self), uInt(data.count))
            return UInt32(result)
        }
    }

    private static func rawDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        var stream = z_stream()
        let count = data.count

        return data.withUnsafeBytes { rawBuffer -> Data? in
            guard let baseAddress = rawBuffer.baseAddress else { return nil }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: baseAddress.assumingMemoryBound(to: Bytef.self))
            stream.avail_in = uInt(count)

            // -MAX_WBITS (-15) produces raw deflate stream expected inside ZIP entries
            guard deflateInit2_(
                &stream,
                Z_DEFAULT_COMPRESSION,
                Z_DEFLATED,
                -15,
                8,
                Z_DEFAULT_STRATEGY,
                ZLIB_VERSION,
                Int32(MemoryLayout<z_stream>.size)
            ) == Z_OK else {
                return nil
            }
            defer { deflateEnd(&stream) }

            var compressed = Data()
            let chunkSize = 32768
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
            defer { buffer.deallocate() }

            var status: Int32 = Z_OK
            repeat {
                stream.next_out = buffer
                stream.avail_out = uInt(chunkSize)
                status = deflate(&stream, Z_FINISH)
                let written = chunkSize - Int(stream.avail_out)
                if written > 0 {
                    compressed.append(buffer, count: written)
                }
            } while status == Z_OK && stream.avail_out == 0

            guard status == Z_STREAM_END else { return nil }
            return compressed
        }
    }

    private static func currentDOSTimeAndDate() -> (time: UInt16, date: UInt16) {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        let year = max(1980, comps.year ?? 2026) - 1980
        let month = max(1, min(12, comps.month ?? 1))
        let day = max(1, min(31, comps.day ?? 1))
        let hour = max(0, min(23, comps.hour ?? 0))
        let minute = max(0, min(59, comps.minute ?? 0))
        let second = max(0, min(58, comps.second ?? 0)) / 2

        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
