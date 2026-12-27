import Foundation
import SwiftUI
import UIKit
import CoreText
import Compression
import Combine

struct CustomSubtitleFont: Identifiable, Codable, Hashable {
    let id: String
    let familyName: String
    let displayName: String
    let fileName: String
    let sourceHint: String
}

enum FontImportError: LocalizedError {
    case invalidURL
    case unsupportedFormat(String)
    case downloadFailed(String)
    case registrationFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Link font không hợp lệ."
        case .unsupportedFormat(let detail):
            return detail
        case .downloadFailed(let detail):
            return "Không tải được font: \(detail)"
        case .registrationFailed:
            return "Tệp này không phải font chữ hợp lệ trên iOS (.ttf, .otf, .ttc, .woff)."
        }
    }
}

@MainActor
final class CustomFontManager: ObservableObject {
    static let shared = CustomFontManager()

    static let builtInFonts: [(family: String, title: String)] = [
        ("", "Mặc định"),
        ("Helvetica Neue", "Helvetica Neue"),
        ("Avenir Next", "Avenir Next"),
        ("Baskerville", "Baskerville"),
        ("Georgia", "Georgia"),
        ("Palatino", "Palatino"),
        ("Menlo", "Menlo"),
        ("Marker Felt", "Marker Felt")
    ]

    @Published private(set) var customFonts: [CustomSubtitleFont] = []
    @Published var isImporting: Bool = false

    private let defaultsKey = "pref.customSubtitleFonts.v1"

    private var fontsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CustomFonts", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private init() {
        loadAndRegisterSavedFonts()
    }

    func registerAllOnLaunch() {
        for font in customFonts {
            let fileURL = fontsDirectory.appendingPathComponent(font.fileName)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                var cfErr: Unmanaged<CFError>?
                _ = CTFontManagerRegisterFontsForURL(fileURL as CFURL, .process, &cfErr)
            }
        }
    }

    private func loadAndRegisterSavedFonts() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let list = try? JSONDecoder().decode([CustomSubtitleFont].self, from: data) else {
            customFonts = []
            return
        }
        customFonts = list.filter { FileManager.default.fileExists(atPath: fontsDirectory.appendingPathComponent($0.fileName).path) }
        registerAllOnLaunch()
    }

    private func saveMetadata() {
        if let data = try? JSONEncoder().encode(customFonts) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func deleteFont(_ font: CustomSubtitleFont) {
        let fileURL = fontsDirectory.appendingPathComponent(font.fileName)
        var cfErr: Unmanaged<CFError>?
        _ = CTFontManagerUnregisterFontsForURL(fileURL as CFURL, .process, &cfErr)
        try? FileManager.default.removeItem(at: fileURL)
        customFonts.removeAll { $0.id == font.id }
        saveMetadata()
        if AppPreferences.shared.subtitleFontFamily == font.familyName {
            AppPreferences.shared.subtitleFontFamily = ""
        }
    }

    func importFont(fromFileURL srcURL: URL) async throws -> CustomSubtitleFont {
        isImporting = true
        defer { isImporting = false }

        let didStart = srcURL.startAccessingSecurityScopedResource()
        defer { if didStart { srcURL.stopAccessingSecurityScopedResource() } }

        let rawData = try Data(contentsOf: srcURL)
        let fallbackName = srcURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return try installFontData(
            rawData,
            suggestedName: fallbackName.isEmpty ? "Custom Font" : fallbackName,
            originalExt: srcURL.pathExtension.lowercased(),
            sourceHint: "Tệp nội bộ"
        )
    }

    func importFont(fromRemoteURL rawString: String) async throws -> CustomSubtitleFont {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let _ = URL(string: trimmed),
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let proxyURL = URL(string: "\(AppPreferences.shared.normalizedBaseURL)/api/font-proxy?mode=binary&url=\(encoded)") else {
            throw FontImportError.invalidURL
        }

        isImporting = true
        defer { isImporting = false }

        var req = URLRequest(url: proxyURL)
        req.timeoutInterval = 20
        req.setValue("ManiFlix/3.6.10", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw FontImportError.downloadFailed("Không có phản hồi HTTP")
        }
        guard (200..<300).contains(http.statusCode) else {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let msg = obj["error"] as? String, !msg.isEmpty {
                throw FontImportError.downloadFailed(msg)
            }
            throw FontImportError.downloadFailed("HTTP \(http.statusCode)")
        }

        let headerFam = (http.value(forHTTPHeaderField: "X-Font-Family") ?? "").removingPercentEncoding ?? ""
        let suggested = headerFam.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Remote Font" : headerFam
        let extFromMime: String = {
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if ct.contains("otf") { return "otf" }
            if ct.contains("woff2") { return "woff2" }
            if ct.contains("woff") { return "woff" }
            return "ttf"
        }()

        return try installFontData(
            data,
            suggestedName: suggested,
            originalExt: extFromMime,
            sourceHint: trimmed
        )
    }

    private func installFontData(
        _ inputData: Data,
        suggestedName: String,
        originalExt: String,
        sourceHint: String
    ) throws -> CustomSubtitleFont {
        guard inputData.count >= 16 else {
            throw FontImportError.registrationFailed
        }

        var fontData = inputData
        var targetExt = originalExt.isEmpty ? "ttf" : originalExt

        if isMagic(fontData, "wOF2") || targetExt == "woff2" {
            throw FontImportError.unsupportedFormat("iOS CoreText không đọc trực tiếp tệp .woff2 nội bộ; hãy dùng file .ttf/.otf/.ttc/.woff hoặc dán link Google Fonts/URL trực tiếp.")
        }

        if isMagic(fontData, "wOFF") || targetExt == "woff" {
            guard let converted = decodeWoff1ToSfnt(fontData) else {
                throw FontImportError.registrationFailed
            }
            fontData = converted
            targetExt = isMagic(converted, "OTTO") ? "otf" : "ttf"
        } else if isMagic(fontData, "OTTO") {
            targetExt = "otf"
        } else if isMagic(fontData, "ttcf") {
            targetExt = "ttc"
        } else {
            targetExt = "ttf"
        }

        let fileId = UUID().uuidString.lowercased()
        let fileName = "font_\(fileId).\(targetExt)"
        let dstURL = fontsDirectory.appendingPathComponent(fileName)
        try fontData.write(to: dstURL, options: [.atomic])

        var regErr: Unmanaged<CFError>?
        let ok = CTFontManagerRegisterFontsForURL(dstURL as CFURL, .process, &regErr)
        guard ok else {
            try? FileManager.default.removeItem(at: dstURL)
            throw FontImportError.registrationFailed
        }

        var realFamily = suggestedName
        if let descs = CTFontManagerCreateFontDescriptorsFromURL(dstURL as CFURL) as? [CTFontDescriptor],
           let first = descs.first,
           let fam = CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String,
           !fam.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            realFamily = fam.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let item = CustomSubtitleFont(
            id: fileId,
            familyName: realFamily,
            displayName: realFamily,
            fileName: fileName,
            sourceHint: sourceHint
        )

        customFonts.removeAll { $0.familyName.caseInsensitiveCompare(realFamily) == .orderedSame }
        customFonts.append(item)
        saveMetadata()
        AppPreferences.shared.subtitleFontFamily = realFamily
        return item
    }

    private func isMagic(_ data: Data, _ ascii4: String) -> Bool {
        guard data.count >= 4, let prefix = String(data: data.prefix(4), encoding: .ascii) else { return false }
        return prefix == ascii4
    }

    private func decodeWoff1ToSfnt(_ woff: Data) -> Data? {
        guard woff.count >= 44, isMagic(woff, "wOFF") else { return nil }
        func u32(_ off: Int) -> UInt32 {
            UInt32(woff[off]) << 24 | UInt32(woff[off + 1]) << 16 | UInt32(woff[off + 2]) << 8 | UInt32(woff[off + 3])
        }
        func u16(_ off: Int) -> UInt16 {
            UInt16(woff[off]) << 8 | UInt16(woff[off + 1])
        }

        let flavor = u32(4)
        let numTables = Int(u16(12))
        guard numTables > 0, numTables < 256, woff.count >= 44 + numTables * 20 else { return nil }

        var entrySelector: UInt16 = 0
        while (1 << Int(entrySelector + 1)) <= numTables {
            entrySelector += 1
        }
        let searchRange = UInt16(1 << Int(entrySelector)) * 16
        let rangeShift = UInt16(numTables) * 16 - searchRange

        struct TableOut {
            let tag: Data
            let origChecksum: UInt32
            let offset: UInt32
            let origLength: UInt32
            let paddedData: Data
        }

        var tables: [TableOut] = []
        var curOffset = UInt32(12 + numTables * 16)

        for i in 0..<numTables {
            let rec = 44 + i * 20
            let tag = woff.subdata(in: rec..<(rec + 4))
            let tOff = Int(u32(rec + 4))
            let compLen = Int(u32(rec + 8))
            let origLen = Int(u32(rec + 12))
            let origChecksum = u32(rec + 16)
            guard tOff >= 0, compLen > 0, tOff + compLen <= woff.count, origLen > 0, origLen <= 12 * 1024 * 1024 else {
                return nil
            }
            let slice = woff.subdata(in: tOff..<(tOff + compLen))
            let rawTable: Data
            if compLen < origLen {
                guard slice.count > 2 else { return nil }
                let strippedDeflate = slice.subdata(in: 2..<slice.count)
                var dest = Data(count: origLen)
                let decodedSize = dest.withUnsafeMutableBytes { outPtr -> Int in
                    strippedDeflate.withUnsafeBytes { inPtr -> Int in
                        guard let outBase = outPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                              let inBase = inPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                        return compression_decode_buffer(outBase, origLen, inBase, strippedDeflate.count, nil, COMPRESSION_ZLIB)
                    }
                }
                guard decodedSize == origLen else { return nil }
                rawTable = dest
            } else {
                rawTable = slice
            }

            let pad = (4 - (rawTable.count % 4)) % 4
            var padded = rawTable
            if pad > 0 { padded.append(Data(repeating: 0, count: pad)) }

            tables.append(TableOut(
                tag: tag,
                origChecksum: origChecksum,
                offset: curOffset,
                origLength: UInt32(rawTable.count),
                paddedData: padded
            ))
            curOffset += UInt32(padded.count)
        }

        func appendU32(_ d: inout Data, _ v: UInt32) {
            var be = v.bigEndian
            d.append(Data(bytes: &be, count: 4))
        }
        func appendU16(_ d: inout Data, _ v: UInt16) {
            var be = v.bigEndian
            d.append(Data(bytes: &be, count: 2))
        }

        var sfnt = Data()
        appendU32(&sfnt, flavor)
        appendU16(&sfnt, UInt16(numTables))
        appendU16(&sfnt, searchRange)
        appendU16(&sfnt, entrySelector)
        appendU16(&sfnt, rangeShift)

        for t in tables {
            sfnt.append(t.tag)
            appendU32(&sfnt, t.origChecksum)
            appendU32(&sfnt, t.offset)
            appendU32(&sfnt, t.origLength)
        }
        for t in tables {
            sfnt.append(t.paddedData)
        }
        return sfnt
    }
}
