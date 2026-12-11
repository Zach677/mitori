//
//  BundledDocument.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/11.
//

import Foundation

enum BundledDocument {
    case openSourceLicenses

    var title: String {
        switch self {
        case .openSourceLicenses:
            "Open Source Licenses"
        }
    }

    private var resourceName: String {
        switch self {
        case .openSourceLicenses:
            "OpenSourceLicenses"
        }
    }

    func text(in bundle: Bundle = .main) -> String {
        guard let url = bundle.url(forResource: resourceName, withExtension: "md"),
              let content = try? String(contentsOf: url, encoding: .utf8)
        else {
            return "Resource not found. Please check your installation."
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
