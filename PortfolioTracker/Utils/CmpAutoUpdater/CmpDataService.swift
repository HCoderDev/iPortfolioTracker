//
//  CmpDataService.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import Foundation

final class CmpDataService {
    
    static let shared = CmpDataService()
    
    private let urlSession: URLSession
    
    init(session: URLSession? = nil) {
        if let session = session {
            self.urlSession = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.waitsForConnectivity = false
            self.urlSession = URLSession(configuration: config)
        }
    }
    
    // MARK: - Core Fetch Method
    
    /// Fetches CMP for a specific symbol using the provided category CMP configuration.
    func fetchCmp(
        config: CategoryCmpConfig,
        symbol: String,
        captureRawPreview: Bool = false
    ) async -> CmpFetchResult {
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSymbol.isEmpty else {
            return .failure(message: "Symbol/Identifier is empty.")
        }
        
        guard !config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(message: "Category API Base URL is not configured.")
        }
        
        guard !config.cmpJsonPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(message: "CMP JSON extraction path is not configured.")
        }
        
        // 1. Construct and validate URL
        let url: URL
        do {
            url = try CmpSecurityValidator.constructURL(
                template: config.baseURL,
                placeholder: config.symbolPlaceholder,
                symbol: trimmedSymbol
            )
        } catch {
            return .failure(message: error.localizedDescription)
        }
        
        // 2. Build Request
        var request = URLRequest(url: url)
        request.httpMethod = config.httpMethod.isEmpty ? "GET" : config.httpMethod.uppercased()
        request.timeoutInterval = TimeInterval(config.timeoutSeconds)
        
        // Default User-Agent if none specified
        var hasUserAgent = false
        
        // Parse custom headers
        if let headersDict = parseHeadersJSON(config.headersJSON) {
            for (key, val) in headersDict {
                request.setValue(val, forHTTPHeaderField: key)
                if key.localizedCaseInsensitiveCompare("User-Agent") == .orderedSame {
                    hasUserAgent = true
                }
            }
        }
        
        if !hasUserAgent {
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        // 3. Execute with Retries
        let maxAttempts = max(1, 1 + config.retryCount)
        var lastError: Error?
        var lastStatusCode: Int?
        var lastRawPreview: String?
        
        for attempt in 1...maxAttempts {
            do {
                let (data, response) = try await urlSession.data(for: request)
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    return .failure(message: "Invalid response from server.")
                }
                
                lastStatusCode = httpResponse.statusCode
                
                // Payload size check
                if data.count > CmpSecurityValidator.maxPayloadBytes {
                    throw CmpSecurityError.payloadTooLarge(data.count)
                }
                
                // Formulate raw preview if requested or on failure
                if captureRawPreview || httpResponse.statusCode != 200 {
                    lastRawPreview = formatRawPreview(data: data)
                }
                
                // Check HTTP Status
                switch httpResponse.statusCode {
                case 200...299:
                    // Parse JSON
                    let jsonObject: Any
                    do {
                        jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
                    } catch {
                        return .failure(
                            message: "Failed to parse response as JSON: \(error.localizedDescription)",
                            httpStatusCode: httpResponse.statusCode,
                            rawPreview: lastRawPreview
                        )
                    }
                    
                    // Extract CMP
                    let extractedCmp: Double
                    do {
                        extractedCmp = try JsonPathExtractor.extractCMP(from: jsonObject, path: config.cmpJsonPath)
                    } catch {
                        return .failure(
                            message: "CMP extraction failed: \(error.localizedDescription)",
                            httpStatusCode: httpResponse.statusCode,
                            rawPreview: lastRawPreview
                        )
                    }
                    
                    // Extract Date
                    let dateExtraction = JsonPathExtractor.extractDate(
                        from: jsonObject,
                        path: config.dateJsonPath,
                        configuredFormat: config.dateFormat
                    )
                    
                    // Extract Currency
                    let currency = JsonPathExtractor.extractCurrency(
                        from: jsonObject,
                        path: config.currencyJsonPath
                    )
                    
                    return CmpFetchResult(
                        isSuccess: true,
                        price: extractedCmp,
                        priceDate: dateExtraction.date,
                        priceDateString: dateExtraction.dateString,
                        currency: currency,
                        retrievedAt: Date(),
                        errorMessage: nil,
                        httpStatusCode: httpResponse.statusCode,
                        rawResponsePreview: lastRawPreview
                    )
                    
                case 404:
                    return .failure(
                        message: "Symbol '\(trimmedSymbol)' not found (HTTP 404).",
                        httpStatusCode: 404,
                        rawPreview: lastRawPreview
                    )
                case 429:
                    if attempt < maxAttempts {
                        try await Task.sleep(nanoseconds: 1_000_000_000) // 1s backoff for 429
                        continue
                    }
                    return .failure(
                        message: "Rate limit exceeded (HTTP 429). Please try again later.",
                        httpStatusCode: 429,
                        rawPreview: lastRawPreview
                    )
                case 500...599:
                    if attempt < maxAttempts {
                        try await Task.sleep(nanoseconds: 500_000_000)
                        continue
                    }
                    return .failure(
                        message: "Server error (HTTP \(httpResponse.statusCode)).",
                        httpStatusCode: httpResponse.statusCode,
                        rawPreview: lastRawPreview
                    )
                default:
                    return .failure(
                        message: "HTTP error \(httpResponse.statusCode).",
                        httpStatusCode: httpResponse.statusCode,
                        rawPreview: lastRawPreview
                    )
                }
                
            } catch {
                lastError = error
                if attempt < maxAttempts {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    continue
                }
            }
        }
        
        let errMsg = lastError?.localizedDescription ?? "Network request failed."
        return .failure(message: errMsg, httpStatusCode: lastStatusCode, rawPreview: lastRawPreview)
    }
    
    // MARK: - Testing Endpoint
    
    /// Tests configuration against a live endpoint with raw response capture for inspection.
    func testConfiguration(
        config: CategoryCmpConfig,
        sampleSymbol: String
    ) async -> CmpFetchResult {
        return await fetchCmp(config: config, symbol: sampleSymbol, captureRawPreview: true)
    }
    
    // MARK: - Fetch for Asset
    
    /// Fetches latest CMP for a given Asset using its Category's configuration.
    func fetchCmpForAsset(_ asset: Asset) async -> CmpFetchResult {
        guard let category = asset.category else {
            return .failure(message: "Asset has no assigned Category.")
        }
        
        let config = category.cmpConfig
        guard config.isEnabled else {
            return .failure(message: "CMP Auto Update is not enabled for Category '\(category.name)'.")
        }
        
        let symbol = asset.externalCmpSymbol.isEmpty ? asset.ticker : asset.externalCmpSymbol
        guard !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(message: "Asset '\(asset.name)' has no External Symbol or Ticker configured.")
        }
        
        return await fetchCmp(config: config, symbol: symbol, captureRawPreview: false)
    }
    
    // MARK: - Helpers
    
    private func parseHeadersJSON(_ rawJson: String) -> [String: String]? {
        let clean = rawJson.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let data = clean.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: String]
    }
    
    private func formatRawPreview(data: Data) -> String {
        guard let jsonObject = try? JSONSerialization.jsonObject(with: data),
              let prettyData = try? JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted]),
              let str = String(data: prettyData, encoding: .utf8) else {
            return String(data: data.prefix(2000), encoding: .utf8) ?? "<non-utf8 data>"
        }
        
        if str.count > 4000 {
            return String(str.prefix(4000)) + "\n... (truncated)"
        }
        return str
    }
}
