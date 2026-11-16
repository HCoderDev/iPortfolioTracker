//
//  CmpAutoUpdaterTests.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import Foundation
import SwiftData
import Combine

// MARK: - Mock URL Protocol for Tests

final class MockURLProtocol: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    
    override class func canInit(with request: URLRequest) -> Bool {
        return true
    }
    
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }
    
    override func startLoading() {
        guard let handler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: NSError(domain: "MockURLProtocol", code: -1, userInfo: [NSLocalizedDescriptionKey: "No handler provided"]))
            return
        }
        
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    
    override func stopLoading() {}
}

// MARK: - Automated Test Suite Runner

@MainActor
final class CmpAutoUpdaterTests {
    
    struct TestReport {
        let name: String
        let passed: Bool
        let message: String
    }
    
    static func runAllTests() async -> [TestReport] {
        var reports: [TestReport] = []
        
        reports.append(testYahooFinanceExtraction())
        reports.append(testMFAPIExtraction())
        reports.append(testUrlSymbolSubstitutionAndEncoding())
        reports.append(testSSRFValidation())
        reports.append(testMissingJsonPath())
        reports.append(testInvalidCMPValues())
        reports.append(testDateParsingVariations())
        reports.append(await testMockedNetworkFetchAndRetry())
        reports.append(await testSequentialBulkExecutionAndApply())
        
        return reports
    }
    
    // MARK: - 1. Yahoo Finance Extraction Test
    
    static func testYahooFinanceExtraction() -> TestReport {
        let sampleJson = """
        {
          "chart": {
            "result": [
              {
                "meta": {
                  "currency": "INR",
                  "symbol": "RELIANCE.NS",
                  "regularMarketPrice": 1335.4,
                  "regularMarketTime": 1794391194,
                  "exchangeName": "NSI"
                }
              }
            ]
          }
        }
        """
        
        do {
            let data = sampleJson.data(using: .utf8)!
            let json = try JSONSerialization.jsonObject(with: data)
            let config = CategoryCmpConfig.yahooFinance
            
            let price = try JsonPathExtractor.extractCMP(from: json, path: config.cmpJsonPath)
            guard abs(price - 1335.4) < 0.001 else {
                return TestReport(name: "Yahoo Finance Extraction", passed: false, message: "Expected 1335.4, got \(price)")
            }
            
            let dateResult = JsonPathExtractor.extractDate(from: json, path: config.dateJsonPath)
            guard dateResult.date != nil else {
                return TestReport(name: "Yahoo Finance Extraction", passed: false, message: "Date was not parsed from epoch seconds.")
            }
            
            let currency = JsonPathExtractor.extractCurrency(from: json, path: config.currencyJsonPath)
            guard currency == "INR" else {
                return TestReport(name: "Yahoo Finance Extraction", passed: false, message: "Expected INR, got \(currency ?? "nil")")
            }
            
            return TestReport(name: "Yahoo Finance Extraction", passed: true, message: "Price 1335.4, Date, and INR extracted successfully.")
        } catch {
            return TestReport(name: "Yahoo Finance Extraction", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 2. MFAPI Extraction Test
    
    static func testMFAPIExtraction() -> TestReport {
        let sampleJson = """
        {
          "meta": {
            "scheme_code": 122639,
            "scheme_name": "Parag Parikh Flexi Cap Fund",
            "fund_house": "PPFAS"
          },
          "data": [
            {
              "date": "09-11-2026",
              "nav": "93.98840"
            }
          ],
          "status": "SUCCESS"
        }
        """
        
        do {
            let data = sampleJson.data(using: .utf8)!
            let json = try JSONSerialization.jsonObject(with: data)
            let config = CategoryCmpConfig.mfapi
            
            let price = try JsonPathExtractor.extractCMP(from: json, path: config.cmpJsonPath)
            guard abs(price - 93.98840) < 0.0001 else {
                return TestReport(name: "MFAPI Extraction", passed: false, message: "Expected 93.98840, got \(price)")
            }
            
            let dateResult = JsonPathExtractor.extractDate(from: json, path: config.dateJsonPath, configuredFormat: config.dateFormat)
            guard dateResult.date != nil, dateResult.dateString == "09-11-2026" else {
                return TestReport(name: "MFAPI Extraction", passed: false, message: "Date string '09-11-2026' was not parsed properly.")
            }
            
            return TestReport(name: "MFAPI Extraction", passed: true, message: "String NAV 93.98840 and date '09-11-2026' extracted successfully.")
        } catch {
            return TestReport(name: "MFAPI Extraction", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 3. URL Substitution & Encoding Test
    
    static func testUrlSymbolSubstitutionAndEncoding() -> TestReport {
        do {
            let template = "https://query1.finance.yahoo.com/v8/finance/chart/{symbol}?range=1d"
            let symbol = "M&M.NS"
            let url = try CmpSecurityValidator.constructURL(template: template, symbol: symbol)
            
            guard url.absoluteString.contains("M%26M.NS") || url.absoluteString.contains("M&M.NS") else {
                return TestReport(name: "URL Substitution & Encoding", passed: false, message: "URL does not contain valid symbol substitution: \(url.absoluteString)")
            }
            
            return TestReport(name: "URL Substitution & Encoding", passed: true, message: "URL constructed safely: \(url.absoluteString)")
        } catch {
            return TestReport(name: "URL Substitution & Encoding", passed: false, message: error.localizedDescription)
        }
    }
    
    // MARK: - 4. SSRF Validation Test
    
    static func testSSRFValidation() -> TestReport {
        let blockedUrls = [
            "http://localhost:8080/price",
            "http://127.0.0.1:3000/cmp",
            "http://192.168.1.10/quote",
            "http://10.0.0.1/data",
            "http://169.254.169.254/latest/meta-data",
            "ftp://example.com/file",
            "file:///etc/passwd"
        ]
        
        for u in blockedUrls {
            do {
                _ = try CmpSecurityValidator.validateURLString(u)
                return TestReport(name: "SSRF Security Validation", passed: false, message: "Failed to block unsafe URL: \(u)")
            } catch {
                // Expected to throw
            }
        }
        
        do {
            let valid = try CmpSecurityValidator.validateURLString("https://api.mfapi.in/mf/122639/latest")
            guard valid.host == "api.mfapi.in" else {
                return TestReport(name: "SSRF Security Validation", passed: false, message: "Valid URL was rejected")
            }
        } catch {
            return TestReport(name: "SSRF Security Validation", passed: false, message: "Valid URL threw error: \(error)")
        }
        
        return TestReport(name: "SSRF Security Validation", passed: true, message: "All 7 SSRF / private network attacks successfully blocked.")
    }
    
    // MARK: - 5. Missing JSON Path Test
    
    static func testMissingJsonPath() -> TestReport {
        let json: [String: Any] = ["status": "SUCCESS", "result": ["value": 100]]
        do {
            _ = try JsonPathExtractor.extractCMP(from: json, path: "result.nonExistentKey")
            return TestReport(name: "Missing JSON Path", passed: false, message: "Should have failed for missing path.")
        } catch {
            return TestReport(name: "Missing JSON Path", passed: true, message: "Properly threw pathNotFound error.")
        }
    }
    
    // MARK: - 6. Invalid CMP Values Test
    
    static func testInvalidCMPValues() -> TestReport {
        let jsonNegative: [String: Any] = ["price": -10.5]
        let jsonZero: [String: Any] = ["price": 0.0]
        let jsonInvalidStr: [String: Any] = ["price": "N/A"]
        
        do {
            _ = try JsonPathExtractor.extractCMP(from: jsonNegative, path: "price")
            return TestReport(name: "Invalid CMP Values", passed: false, message: "Accepted negative price.")
        } catch {}
        
        do {
            _ = try JsonPathExtractor.extractCMP(from: jsonZero, path: "price")
            return TestReport(name: "Invalid CMP Values", passed: false, message: "Accepted zero price.")
        } catch {}
        
        do {
            _ = try JsonPathExtractor.extractCMP(from: jsonInvalidStr, path: "price")
            return TestReport(name: "Invalid CMP Values", passed: false, message: "Accepted non-numeric string.")
        } catch {}
        
        return TestReport(name: "Invalid CMP Values", passed: true, message: "Negative, zero, and unparseable prices properly rejected.")
    }
    
    // MARK: - 7. Date Parsing Variations Test
    
    static func testDateParsingVariations() -> TestReport {
        let json: [String: Any] = [
            "epochSeconds": 1700000000,
            "epochMillis": 1700000000000,
            "isoDate": "2026-11-09T10:30:00Z",
            "dmyDate": "09-11-2026"
        ]
        
        let res1 = JsonPathExtractor.extractDate(from: json, path: "epochSeconds")
        let res2 = JsonPathExtractor.extractDate(from: json, path: "epochMillis")
        let res3 = JsonPathExtractor.extractDate(from: json, path: "isoDate")
        let res4 = JsonPathExtractor.extractDate(from: json, path: "dmyDate", configuredFormat: "dd-MM-yyyy")
        
        guard res1.date != nil, res2.date != nil, res3.date != nil, res4.date != nil else {
            return TestReport(name: "Date Parsing Variations", passed: false, message: "One of the date variations failed to parse.")
        }
        
        return TestReport(name: "Date Parsing Variations", passed: true, message: "Epoch sec, millis, ISO8601, and custom dd-MM-yyyy all parsed.")
    }
    
    // MARK: - 8. Mocked Network Fetch & Retry Test
    
    static func testMockedNetworkFetchAndRetry() async -> TestReport {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let service = CmpDataService(session: session)
        
        var attempts = 0
        MockURLProtocol.requestHandler = { request in
            attempts += 1
            if attempts == 1 {
                let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
                return (response, Data())
            } else {
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                let data = """
                {"price": 150.0}
                """.data(using: .utf8)!
                return (response, data)
            }
        }
        
        var cmpConfig = CategoryCmpConfig.empty
        cmpConfig.isEnabled = true
        cmpConfig.baseURL = "https://example.com/api/{symbol}"
        cmpConfig.cmpJsonPath = "price"
        cmpConfig.retryCount = 1
        
        let result = await service.fetchCmp(config: cmpConfig, symbol: "TEST")
        
        guard result.isSuccess, let p = result.price, abs(p - 150.0) < 0.001 else {
            return TestReport(name: "Network Fetch & Retry", passed: false, message: "Fetch failed or price mismatch: \(result.errorMessage ?? "")")
        }
        
        guard attempts == 2 else {
            return TestReport(name: "Network Fetch & Retry", passed: false, message: "Expected 2 attempts on retry, got \(attempts)")
        }
        
        return TestReport(name: "Network Fetch & Retry", passed: true, message: "Successfully recovered after HTTP 500 retry.")
    }
    
    // MARK: - 9. Sequential Bulk Execution & Apply Test
    
    static func testSequentialBulkExecutionAndApply() async -> TestReport {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let service = CmpDataService(session: session)
        
        MockURLProtocol.requestHandler = { request in
            let urlStr = request.url?.absoluteString ?? ""
            if urlStr.contains("ASSET1") {
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                let data = "{\"price\": 250.0}".data(using: .utf8)!
                return (response, data)
            } else if urlStr.contains("ASSET2") {
                let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                return (response, Data())
            } else {
                let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
                return (response, Data())
            }
        }
        
        // Setup in-memory SwiftData container
        let schema = Schema([Category.self, Asset.self])
        let modelConfig = ModelConfiguration(isStoredInMemoryOnly: true)
        guard let container = try? ModelContainer(for: schema, configurations: [modelConfig]) else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Could not initialize in-memory ModelContainer.")
        }
        
        let context = container.mainContext
        
        let testCategory = Category(name: "Test Equities", currencyCode: "INR")
        var catConfig = CategoryCmpConfig.empty
        catConfig.isEnabled = true
        catConfig.baseURL = "https://example.com/quote/{symbol}"
        catConfig.cmpJsonPath = "price"
        testCategory.cmpConfig = catConfig
        context.insert(testCategory)
        
        // Asset 1: Configured (will succeed)
        let asset1 = Asset(name: "Asset One", currentPrice: 100.0, category: testCategory)
        asset1.externalCmpSymbol = "ASSET1"
        context.insert(asset1)
        
        // Asset 2: Configured (will fail 404)
        let asset2 = Asset(name: "Asset Two", currentPrice: 200.0, category: testCategory)
        asset2.externalCmpSymbol = "ASSET2"
        context.insert(asset2)
        
        // Asset 3: Missing symbol (will be ignored)
        let asset3 = Asset(name: "Asset Three", currentPrice: 300.0, category: testCategory)
        asset3.externalCmpSymbol = ""
        context.insert(asset3)
        
        try? context.save()
        
        let processor = BulkCmpProcessor(dataService: service)
        await processor.startBulkUpdate(for: testCategory)
        
        guard processor.successfulCount == 1 else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Expected 1 successful, got \(processor.successfulCount)")
        }
        guard processor.failedCount == 1 else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Expected 1 failed, got \(processor.failedCount)")
        }
        guard processor.ignoredCount == 1 else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Expected 1 ignored, got \(processor.ignoredCount)")
        }
        
        // Apply results
        let applyCounts = processor.applyResults(onlySelected: false, category: testCategory, modelContext: context)
        guard applyCounts.applied == 1 else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Expected 1 applied, got \(applyCounts.applied)")
        }
        
        // Verify values
        guard abs(asset1.currentPrice - 250.0) < 0.001 else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Asset 1 price not updated to 250.0: \(asset1.currentPrice)")
        }
        guard abs(asset2.currentPrice - 200.0) < 0.001 else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Asset 2 price was erroneously modified: \(asset2.currentPrice)")
        }
        guard abs(asset3.currentPrice - 300.0) < 0.001 else {
            return TestReport(name: "Sequential Bulk Execution & Apply", passed: false, message: "Asset 3 price was erroneously modified: \(asset3.currentPrice)")
        }
        
        return TestReport(name: "Sequential Bulk Execution & Apply", passed: true, message: "1 success applied to 250.0, 1 failed kept at 200.0, 1 ignored kept at 300.0.")
    }
}
