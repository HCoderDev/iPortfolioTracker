//
//  CmpSecurityValidator.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import Foundation

enum CmpSecurityError: LocalizedError {
    case invalidURL(String)
    case unsupportedScheme(String)
    case restrictedHost(String)
    case dangerousSymbol(String)
    case payloadTooLarge(Int)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "The configured URL '\(url)' is not a valid URL."
        case .unsupportedScheme(let scheme):
            return "Protocol '\(scheme)' is not allowed. Only HTTP and HTTPS are permitted."
        case .restrictedHost(let host):
            return "Access to host '\(host)' is restricted for security (private or local network)."
        case .dangerousSymbol(let sym):
            return "Symbol '\(sym)' contains invalid or unsafe characters."
        case .payloadTooLarge(let bytes):
            return "API response exceeded maximum allowed size (\(bytes / 1024) KB)."
        }
    }
}

struct CmpSecurityValidator {
    
    static let maxPayloadBytes: Int = 5 * 1024 * 1024 // 5 MB
    
    /// Validates an absolute URL string for SSRF and protocol safety.
    static func validateURLString(_ urlString: String) throws -> URL {
        let clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: clean), let scheme = url.scheme?.lowercased() else {
            throw CmpSecurityError.invalidURL(urlString)
        }
        
        // Protocol check
        guard scheme == "https" || scheme == "http" else {
            throw CmpSecurityError.unsupportedScheme(scheme)
        }
        
        // Host check
        guard let host = url.host?.lowercased() else {
            throw CmpSecurityError.invalidURL(urlString)
        }
        
        if isRestrictedHost(host) {
            throw CmpSecurityError.restrictedHost(host)
        }
        
        return url
    }
    
    /// Checks if a hostname or IP is local, loopback, or private range.
    static func isRestrictedHost(_ host: String) -> Bool {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        
        // Direct loopback / localhost
        if cleanHost == "localhost" ||
            cleanHost == "127.0.0.1" ||
            cleanHost == "::1" ||
            cleanHost == "0.0.0.0" ||
            cleanHost == "metadata.google.internal" ||
            cleanHost.hasSuffix(".local") ||
            cleanHost.hasSuffix(".internal") ||
            cleanHost.hasSuffix(".lan") ||
            cleanHost.hasSuffix(".corp") {
            return true
        }
        
        // Check IPv4 private and link-local ranges
        let parts = cleanHost.components(separatedBy: ".")
        if parts.count == 4, let p0 = Int(parts[0]), let p1 = Int(parts[1]) {
            // 127.0.0.0/8 (loopback)
            if p0 == 127 { return true }
            // 10.0.0.0/8 (private)
            if p0 == 10 { return true }
            // 172.16.0.0/12 (private)
            if p0 == 172 && (p1 >= 16 && p1 <= 31) { return true }
            // 192.168.0.0/16 (private)
            if p0 == 192 && p1 == 168 { return true }
            // 169.254.0.0/16 (link-local & cloud metadata 169.254.169.254)
            if p0 == 169 && p1 == 254 { return true }
            // 0.0.0.0/8
            if p0 == 0 { return true }
        }
        
        return false
    }
    
    /// Sanitizes an external symbol before URL substitution.
    static func sanitizeSymbol(_ rawSymbol: String) throws -> String {
        let trimmed = rawSymbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CmpSecurityError.dangerousSymbol(rawSymbol)
        }
        
        // Block path traversal and control characters
        if trimmed.contains("..") ||
            trimmed.contains("\0") ||
            trimmed.contains("\r") ||
            trimmed.contains("\n") {
            throw CmpSecurityError.dangerousSymbol(rawSymbol)
        }
        
        // Allowed characters in symbols: alphanumeric, '.', '-', '_', '^', '=', '/'
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            throw CmpSecurityError.dangerousSymbol(rawSymbol)
        }
        
        return encoded
    }
    
    /// Builds full URL by safely substituting the symbol into the template.
    static func constructURL(
        template: String,
        placeholder: String = "{symbol}",
        symbol: String
    ) throws -> URL {
        let cleanTemplate = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTemplate.isEmpty else {
            throw CmpSecurityError.invalidURL(template)
        }
        
        let safeSymbol = try sanitizeSymbol(symbol)
        let token = placeholder.isEmpty ? "{symbol}" : placeholder
        
        let constructedString = cleanTemplate.replacingOccurrences(of: token, with: safeSymbol)
        return try validateURLString(constructedString)
    }
}
