//
//  CmpModels.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import Foundation
import SwiftData
import Combine

// MARK: - Category CMP Configuration

struct CategoryCmpConfig: Codable, Equatable {
    var isEnabled: Bool
    var providerName: String
    var baseURL: String
    var httpMethod: String
    var headersJSON: String
    var queryParamsJSON: String
    var symbolPlaceholder: String
    var cmpJsonPath: String
    var dateJsonPath: String
    var currencyJsonPath: String
    var dateFormat: String
    var timeoutSeconds: Int
    var retryCount: Int
    
    init(
        isEnabled: Bool = false,
        providerName: String = "",
        baseURL: String = "",
        httpMethod: String = "GET",
        headersJSON: String = "{}",
        queryParamsJSON: String = "{}",
        symbolPlaceholder: String = "{symbol}",
        cmpJsonPath: String = "",
        dateJsonPath: String = "",
        currencyJsonPath: String = "",
        dateFormat: String = "",
        timeoutSeconds: Int = 15,
        retryCount: Int = 1
    ) {
        self.isEnabled = isEnabled
        self.providerName = providerName
        self.baseURL = baseURL
        self.httpMethod = httpMethod
        self.headersJSON = headersJSON
        self.queryParamsJSON = queryParamsJSON
        self.symbolPlaceholder = symbolPlaceholder.isEmpty ? "{symbol}" : symbolPlaceholder
        self.cmpJsonPath = cmpJsonPath
        self.dateJsonPath = dateJsonPath
        self.currencyJsonPath = currencyJsonPath
        self.dateFormat = dateFormat
        self.timeoutSeconds = max(3, min(timeoutSeconds, 60))
        self.retryCount = max(0, min(retryCount, 3))
    }
    
    // MARK: - Presets
    
    static var yahooFinance: CategoryCmpConfig {
        CategoryCmpConfig(
            isEnabled: true,
            providerName: "Yahoo Finance",
            baseURL: "https://query1.finance.yahoo.com/v8/finance/chart/{symbol}?range=1d&interval=1m",
            httpMethod: "GET",
            headersJSON: "{\n  \"User-Agent\": \"Mozilla/5.0\"\n}",
            queryParamsJSON: "{}",
            symbolPlaceholder: "{symbol}",
            cmpJsonPath: "chart.result[0].meta.regularMarketPrice",
            dateJsonPath: "chart.result[0].meta.regularMarketTime",
            currencyJsonPath: "chart.result[0].meta.currency",
            dateFormat: "", // epoch seconds automatically handled
            timeoutSeconds: 15,
            retryCount: 1
        )
    }
    
    static var mfapi: CategoryCmpConfig {
        CategoryCmpConfig(
            isEnabled: true,
            providerName: "MFAPI (Mutual Funds)",
            baseURL: "https://api.mfapi.in/mf/{symbol}/latest",
            httpMethod: "GET",
            headersJSON: "{}",
            queryParamsJSON: "{}",
            symbolPlaceholder: "{symbol}",
            cmpJsonPath: "data[0].nav",
            dateJsonPath: "data[0].date",
            currencyJsonPath: "",
            dateFormat: "dd-MM-yyyy",
            timeoutSeconds: 15,
            retryCount: 1
        )
    }
    
    static var empty: CategoryCmpConfig {
        CategoryCmpConfig()
    }
}

// MARK: - CMP Fetch Result

struct CmpFetchResult {
    let isSuccess: Bool
    let price: Double?
    let priceDate: Date?
    let priceDateString: String?
    let currency: String?
    let retrievedAt: Date
    let errorMessage: String?
    let httpStatusCode: Int?
    let rawResponsePreview: String?
    
    init(
        isSuccess: Bool,
        price: Double? = nil,
        priceDate: Date? = nil,
        priceDateString: String? = nil,
        currency: String? = nil,
        retrievedAt: Date = Date(),
        errorMessage: String? = nil,
        httpStatusCode: Int? = nil,
        rawResponsePreview: String? = nil
    ) {
        self.isSuccess = isSuccess
        self.price = price
        self.priceDate = priceDate
        self.priceDateString = priceDateString
        self.currency = currency
        self.retrievedAt = retrievedAt
        self.errorMessage = errorMessage
        self.httpStatusCode = httpStatusCode
        self.rawResponsePreview = rawResponsePreview
    }
    
    static func failure(
        message: String,
        httpStatusCode: Int? = nil,
        rawPreview: String? = nil
    ) -> CmpFetchResult {
        CmpFetchResult(
            isSuccess: false,
            errorMessage: message,
            httpStatusCode: httpStatusCode,
            rawResponsePreview: rawPreview
        )
    }
}

// MARK: - Bulk CMP Status & Models

enum BulkCmpStatus: String, CaseIterable, Identifiable {
    case pending = "Pending"
    case processing = "Processing"
    case success = "Success"
    case failed = "Failed"
    case ignored = "Ignored"
    
    var id: String { rawValue }
}

final class BulkCmpItem: Identifiable, ObservableObject {
    let id = UUID()
    let asset: Asset
    let symbol: String
    let existingPrice: Double
    
    @Published var retrievedPrice: Double?
    @Published var currency: String?
    @Published var priceDate: Date?
    @Published var priceDateString: String?
    @Published var retrievedAt: Date?
    @Published var status: BulkCmpStatus
    @Published var errorMessage: String?
    @Published var isSelected: Bool
    
    init(
        asset: Asset,
        symbol: String,
        existingPrice: Double,
        status: BulkCmpStatus = .pending,
        errorMessage: String? = nil
    ) {
        self.asset = asset
        self.symbol = symbol
        self.existingPrice = existingPrice
        self.status = status
        self.errorMessage = errorMessage
        self.isSelected = (status == .success)
    }
    
    var priceDiff: Double? {
        guard let retrieved = retrievedPrice else { return nil }
        return retrieved - existingPrice
    }
    
    var percentChange: Double? {
        guard let diff = priceDiff, existingPrice > 0 else { return nil }
        return (diff / existingPrice) * 100.0
    }
    
    var formattedPriceDate: String {
        if let d = priceDate {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(from: d)
        } else if let s = priceDateString, !s.isEmpty {
            return s
        } else {
            return "Price date unavailable"
        }
    }
}

struct BulkCmpProgress {
    var total: Int = 0
    var processed: Int = 0
    var successful: Int = 0
    var failed: Int = 0
    var ignored: Int = 0
    var currentAssetName: String = ""
    var currentSymbol: String = ""
    var statusText: String = ""
    var isCompleted: Bool = false
    var isCancelled: Bool = false
    
    var remaining: Int {
        max(0, total - processed)
    }
    
    var percentage: Double {
        guard total > 0 else { return 0.0 }
        return min(100.0, (Double(processed) / Double(total)) * 100.0)
    }
}
