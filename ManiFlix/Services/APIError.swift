import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case badStatus(Int, String)
    case temporarilyUnavailable(status: Int, until: Date)
    case decodingFailed

    var errorDescription: String? {
        let en = UserDefaults.standard.string(forKey: "pref.uiLanguage") == "en"
        switch self {
        case .invalidURL: return en ? "Invalid server address." : "Địa chỉ máy chủ không hợp lệ."
        case .badStatus(let code, let message):
            if !message.isEmpty { return message }
            if code >= 500 { return en ? "ManiFlix is temporarily unavailable. Please try again later." : "Máy chủ ManiFlix tạm thời không phản hồi. Vui lòng thử lại sau." }
            return en ? "Couldn’t complete the request (HTTP \(code))." : "Không thể hoàn tất yêu cầu (HTTP \(code))."
        case .temporarilyUnavailable(let status, _):
            if status == 429 { return en ? "Too many requests. Please try again later." : "Có quá nhiều yêu cầu. Vui lòng thử lại sau." }
            return en ? "ManiFlix is temporarily unavailable. Please try again later." : "Máy chủ ManiFlix tạm thời không phản hồi. Vui lòng thử lại sau."
        case .decodingFailed: return en ? "Couldn’t read the response from ManiFlix." : "Không đọc được dữ liệu từ ManiFlix."
        }
    }

    static func responseError(_ http: HTTPURLResponse, data: Data, now: Date = Date()) -> APIError {
        let code = http.statusCode
        let json = data.count <= 16384 ? (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) : nil
        if code == 429 || (500...599).contains(code) {
            let header = http.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespacesAndNewlines)
            var seconds = header.flatMap { Int($0) }
            if seconds == nil, let header {
                let parser = DateFormatter()
                parser.locale = Locale(identifier: "en_US_POSIX")
                parser.timeZone = TimeZone(secondsFromGMT: 0)
                parser.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
                if let date = parser.date(from: header) {
                    seconds = Int(ceil(date.timeIntervalSince(now)))
                }
            }
            if seconds == nil { seconds = json?["retry_after"] as? Int }
            if let delay = seconds, delay > 0 {
                return .temporarilyUnavailable(status: code, until: now.addingTimeInterval(TimeInterval(min(delay, 86400))))
            }
            if code == 521 {
                return .temporarilyUnavailable(status: code, until: now.addingTimeInterval(120))
            }
            return .badStatus(code, "")
        }
        // Allow short validation messages, never display an arbitrary response body.
        if let message = (json?["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           message.count <= 180, !message.contains(where: { "{}[]<>\n\r".contains($0) }) {
            return .badStatus(code, message)
        }
        return .badStatus(code, "")
    }
}

actor APIRetryWindow {
    private var pending: [String: APIError] = [:]

    private func origin(_ url: URL) -> String {
        "\(url.scheme ?? "")://\(url.host ?? ""):\(url.port ?? -1)"
    }

    func check(_ url: URL, now: Date = Date()) throws {
        for key in [origin(url), url.absoluteString] {
            if case let .temporarilyUnavailable(_, until)? = pending[key] {
                if now < until, let error = pending[key] { throw error }
                pending.removeValue(forKey: key)
            }
        }
    }

    func record(_ error: APIError, for url: URL) {
        guard case let .temporarilyUnavailable(status, until) = error else { return }
        // 521 applies to the origin. A busy single endpoint should not block other routes.
        let key = status == 521 ? origin(url) : url.absoluteString
        if case let .temporarilyUnavailable(_, previous)? = pending[key], previous >= until { return }
        if pending.count >= 128 {
            pending = pending.filter { _, error in
                if case let .temporarilyUnavailable(_, deadline) = error { return deadline > Date() }
                return false
            }
            if pending.count >= 128, let oldest = pending.keys.first { pending.removeValue(forKey: oldest) }
        }
        pending[key] = error
    }
}
