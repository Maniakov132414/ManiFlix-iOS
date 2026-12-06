import SwiftUI

private enum AdminPanelSection: String, CaseIterable, Identifiable {
    case announcements = "Thông báo"
    case users = "Người dùng"
    case comments = "Bình luận"
    case markers = "QC & Mốc cắt"
    case system = "Hệ thống"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .announcements: return "megaphone"
        case .users: return "person.2"
        case .comments: return "bubble.left.and.bubble.right"
        case .markers: return "scissors"
        case .system: return "cpu"
        }
    }
}

struct AdminPanelView: View {
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedSection: AdminPanelSection = .announcements
    @State private var isLoading = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    // 1. Thông báo
    @State private var announcements: [ActiveAnnouncement] = []
    @State private var annTitle = ""
    @State private var annMessage = ""
    @State private var annLevel = "info"
    @State private var annLinkUrl = ""
    @State private var annLinkLabel = ""
    @State private var fundBannerEnabled = true

    // 2. Người dùng
    @State private var users: [AdminUserRecord] = []
    @State private var userQuery = ""

    // 3. Bình luận
    @State private var comments: [AdminCommentRecord] = []
    @State private var commentQuery = ""

    // 4. QC & Mốc cắt
    @State private var markers: [AdminMarkerRecord] = []
    @State private var reports: [AdminAdReportRecord] = []
    @State private var markerQuery = ""
    @State private var newMarkerSlug = ""
    @State private var newMarkerEp = "1"
    @State private var newMarkerType = "ad"
    @State private var newMarkerMode = "cut"
    @State private var newMarkerStart = ""
    @State private var newMarkerEnd = ""
    @State private var newMarkerLabel = ""
    @State private var scanSlug = ""
    @State private var scanTitle = ""
    @State private var scanEp = "1"

    // 5. Hệ thống
    @State private var systemInfo: AdminSystemResponse?

    var body: some View {
        ZStack(alignment: .top) {
            ManiFlixTheme.background(scheme: colorScheme)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                sectionPickerBar
                    .padding(.vertical, 10)

                if let msg = statusMessage {
                    feedbackBanner(text: msg, isError: false)
                }
                if let err = errorMessage {
                    feedbackBanner(text: err, isError: true)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch selectedSection {
                        case .announcements:
                            announcementsSection
                        case .users:
                            usersSection
                        case .comments:
                            commentsSection
                        case .markers:
                            markersSection
                        case .system:
                            systemSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 96)
                }
                .refreshable {
                    await reloadCurrentSection()
                }
            }
        }
        .navigationTitle("Admin")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await reloadCurrentSection() }
                } label: {
                    if isLoading {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .task(id: selectedSection) {
            await reloadCurrentSection()
        }
    }

    private var sectionPickerBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AdminPanelSection.allCases) { sec in
                    let active = selectedSection == sec
                    Button {
                        Haptics.impact(.light)
                        selectedSection = sec
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: sec.icon)
                                .font(.caption.weight(.semibold))
                            Text(sec.rawValue)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(active ? ManiFlixTheme.accentInkColor : ManiFlixTheme.primaryText(colorScheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(active ? prefs.currentAccentColor : ManiFlixTheme.cardFill(colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(active ? prefs.currentAccentColor : ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func feedbackBanner(text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.caption)
                .foregroundColor(isError ? .red : .green)
            Text(text)
                .font(.caption)
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .lineLimit(2)
            Spacer()
            Button {
                if isError { errorMessage = nil } else { statusMessage = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.secondary.opacity(0.15)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill((isError ? Color.red : Color.green).opacity(0.12))
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    // MARK: - 1. Thông báo

    private var announcementsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tạo thông báo mới")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                adminField("Tiêu đề (tuỳ chọn)", text: $annTitle)
                adminField("Nội dung thông báo *", text: $annMessage)

                Picker("Mức độ", selection: $annLevel) {
                    Text("Thông tin").tag("info")
                    Text("Quan trọng").tag("important")
                    Text("Cảnh báo").tag("warn")
                    Text("Bảo trì").tag("maintenance")
                }
                .pickerStyle(.segmented)

                adminField("Link URL (tuỳ chọn)", text: $annLinkUrl)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                adminField("Nhãn nút Link (tuỳ chọn)", text: $annLinkLabel)

                Button {
                    Task { await createAnnouncement() }
                } label: {
                    Text("Phát thông báo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(ManiFlixTheme.accentInkColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(annMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? prefs.currentAccentColor.opacity(0.45) : prefs.currentAccentColor)
                        )
                }
                .buttonStyle(.plain)
                .disabled(annMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Danh sách thông báo (\(announcements.count))")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                    Spacer()
                }

                if announcements.isEmpty {
                    emptyRow("Chưa có thông báo nào.")
                } else {
                    ForEach(announcements) { ann in
                        let isActive = ann.active != false
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                tagBadge(isActive ? "Đang bật" : "Đã tắt", color: isActive ? .green : .secondary)
                                tagBadge((ann.level ?? "info").uppercased(), color: prefs.currentAccentColor)
                                Spacer()
                                if let created = ann.createdAt {
                                    Text(formatTimestamp(created))
                                        .font(.caption2)
                                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                                }
                            }

                            if let t = ann.title, !t.isEmpty {
                                Text(t)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            }

                            Text(ann.message)
                                .font(.caption)
                                .foregroundColor(ManiFlixTheme.primaryText(colorScheme).opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 8) {
                                actionButton(isActive ? "Tắt" : "Bật", tint: isActive ? .orange : .green) {
                                    Task { await toggleAnnouncement(id: ann.id, active: !isActive) }
                                }
                                actionButton("Xoá", tint: .red) {
                                    Task { await deleteAnnouncement(id: ann.id) }
                                }
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(ManiFlixTheme.cardFill(colorScheme))
                        )
                    }
                }
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)
        }
    }

    // MARK: - 2. Người dùng

    private var usersSection: some View {
        let filtered = users.filter { u in
            let q = userQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return u.username.lowercased().contains(q) || (u.displayName ?? "").lowercased().contains(q)
        }

        return VStack(alignment: .leading, spacing: 12) {
            adminField("Tìm theo tên hoặc @username...", text: $userQuery)
                .autocapitalization(.none)
                .disableAutocorrection(true)

            Text("Tổng cộng: \(filtered.count) tài khoản")
                .font(.caption.weight(.semibold))
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))

            if filtered.isEmpty {
                emptyRow("Không tìm thấy người dùng phù hợp.")
            } else {
                ForEach(filtered) { user in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(user.displayName ?? user.username)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                Text("@\(user.username) • \(user.favoritesCount ?? 0) lưu • \(user.historyCount ?? 0) đã xem")
                                    .font(.caption2)
                                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            }
                            Spacer()
                            if user.isSuperAdmin == true {
                                tagBadge("Super Admin", color: .purple)
                            } else if user.isAdmin == true {
                                tagBadge("Admin", color: prefs.currentAccentColor)
                            }
                        }

                        HStack(spacing: 6) {
                            if user.commentBanned == true {
                                tagBadge("Cấm bình luận", color: .orange)
                            }
                            if user.banned == true {
                                tagBadge("Đã khoá", color: .red)
                            }
                        }

                        if user.isSuperAdmin != true {
                            HStack(spacing: 8) {
                                let isAdm = user.isAdmin == true
                                actionButton(isAdm ? "Gỡ Admin" : "Cấp Admin", tint: isAdm ? .orange : prefs.currentAccentColor) {
                                    Task { await updateUserRole(username: user.username, isAdmin: !isAdm) }
                                }

                                let isMute = user.commentBanned == true
                                actionButton(isMute ? "Mở BL" : "Cấm BL", tint: isMute ? .green : .orange) {
                                    Task { await updateUserStatus(username: user.username, commentBanned: !isMute, banned: nil) }
                                }

                                let isBan = user.banned == true
                                actionButton(isBan ? "Mở khoá" : "Khoá TK", tint: isBan ? .green : .red) {
                                    Task { await updateUserStatus(username: user.username, commentBanned: nil, banned: !isBan) }
                                }
                            }
                        }
                    }
                    .padding(12)
                    .adaptiveGlassCard(cornerRadius: 16)
                }
            }
        }
    }

    // MARK: - 3. Bình luận

    private var commentsSection: some View {
        let filtered = comments.filter { c in
            let q = commentQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return c.slug.lowercased().contains(q)
                || c.author.lowercased().contains(q)
                || c.text.lowercased().contains(q)
        }

        return VStack(alignment: .leading, spacing: 12) {
            adminField("Lọc theo slug phim, tác giả hoặc nội dung...", text: $commentQuery)
                .autocapitalization(.none)
                .disableAutocorrection(true)

            Text("Hiển thị \(filtered.count) bình luận gần nhất")
                .font(.caption.weight(.semibold))
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))

            if filtered.isEmpty {
                emptyRow("Chưa có bình luận nào.")
            } else {
                ForEach(filtered) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(item.author)
                                .font(.caption.weight(.bold))
                                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            if item.isAdmin == true {
                                tagBadge("Admin", color: prefs.currentAccentColor)
                            }
                            Spacer()
                            if let ts = item.createdAt, ts > 0 {
                                Text(formatTimestamp(ts))
                                    .font(.caption2)
                                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            }
                        }

                        Text("Phim: \(item.slug)")
                            .font(.caption2)
                            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))

                        Text(item.text)
                            .font(.subheadline)
                            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            .fixedSize(horizontal: false, vertical: true)

                        HStack {
                            Spacer()
                            actionButton("Xoá bình luận", tint: .red) {
                                Task { await deleteComment(slug: item.slug, id: item.id) }
                            }
                        }
                    }
                    .padding(12)
                    .adaptiveGlassCard(cornerRadius: 16)
                }
            }
        }
    }

    // MARK: - 4. QC & Mốc cắt

    private var markersSection: some View {
        let filteredMarkers = markers.filter { m in
            let q = markerQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return m.slug.lowercased().contains(q) || (m.label ?? "").lowercased().contains(q)
        }

        return VStack(alignment: .leading, spacing: 14) {
            // Báo cáo chờ duyệt
            VStack(alignment: .leading, spacing: 10) {
                Text("Báo cáo chờ duyệt (\(reports.count))")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                if reports.isEmpty {
                    emptyRow("Không có báo cáo nào đang chờ.")
                } else {
                    ForEach(reports) { rep in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(rep.slug) • Tập \(rep.ep?.value ?? "1")")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                Spacer()
                                tagBadge(rep.reportType ?? rep.type ?? "report", color: .orange)
                            }
                            if let st = rep.start, let en = rep.end {
                                Text(String(format: "Mốc: %.1fs → %.1fs", st, en))
                                    .font(.caption2)
                                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            }
                            if let lbl = rep.label, !lbl.isEmpty {
                                Text(lbl)
                                    .font(.caption)
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            }
                            HStack(spacing: 8) {
                                actionButton("Duyệt", tint: .green) {
                                    Task { await handleReport(id: rep.id, action: "approve") }
                                }
                                actionButton("Từ chối", tint: .red) {
                                    Task { await handleReport(id: rep.id, action: "reject") }
                                }
                            }
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(ManiFlixTheme.cardFill(colorScheme))
                        )
                    }
                }
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)

            // Thêm mốc cắt / bỏ qua
            VStack(alignment: .leading, spacing: 10) {
                Text("Thêm mốc QC / Intro / Outro")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                adminField("Slug phim *", text: $newMarkerSlug)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)

                HStack(spacing: 8) {
                    adminField("Tập (VD: 1)", text: $newMarkerEp)
                        .autocapitalization(.none)
                    adminField("Nhãn (tuỳ chọn)", text: $newMarkerLabel)
                }

                HStack(spacing: 8) {
                    Picker("Loại", selection: $newMarkerType) {
                        Text("QC").tag("ad")
                        Text("Intro").tag("intro")
                        Text("Recap").tag("recap")
                        Text("Outro").tag("outro")
                        Text("Credit").tag("credit")
                    }
                    .pickerStyle(.menu)

                    Picker("Chế độ", selection: $newMarkerMode) {
                        Text("Cut").tag("cut")
                        Text("Skip").tag("skip")
                        Text("Mark").tag("mark")
                    }
                    .pickerStyle(.menu)
                }

                HStack(spacing: 8) {
                    adminField("Bắt đầu (giây)", text: $newMarkerStart)
                        .keyboardType(.decimalPad)
                    adminField("Kết thúc (giây)", text: $newMarkerEnd)
                        .keyboardType(.decimalPad)
                }

                Button {
                    Task { await saveMarker() }
                } label: {
                    Text("Lưu mốc cắt")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(ManiFlixTheme.accentInkColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(prefs.currentAccentColor)
                        )
                }
                .buttonStyle(.plain)
                .disabled(newMarkerSlug.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)

            // Quét Intro-Skipper
            VStack(alignment: .leading, spacing: 10) {
                Text("Quét Intro-Skipper tự động")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                adminField("Slug phim (để trống để quét hàng loạt)", text: $scanSlug)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                HStack(spacing: 8) {
                    adminField("Tên gốc (tuỳ chọn)", text: $scanTitle)
                    adminField("Tập", text: $scanEp)
                        .frame(width: 72)
                }

                Button {
                    Task { await runIntroScan() }
                } label: {
                    Label("Chạy quét mốc", systemImage: "wand.and.stars")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.blue)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)

            // Danh sách mốc hiện có
            VStack(alignment: .leading, spacing: 10) {
                Text("Mốc đã lưu (\(filteredMarkers.count))")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                adminField("Lọc theo slug hoặc nhãn...", text: $markerQuery)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)

                if filteredMarkers.isEmpty {
                    emptyRow("Chưa có mốc nào.")
                } else {
                    ForEach(filteredMarkers.prefix(60)) { mk in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(mk.slug) • Tập \(mk.ep)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                Text("\(mk.type ?? "ad") (\(mk.mode ?? "cut")): \(String(format: "%.1fs", mk.start)) → \(String(format: "%.1fs", mk.end)) \(mk.label.map { "• \($0)" } ?? "")")
                                    .font(.caption2)
                                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            }
                            Spacer()
                            actionButton("Xoá", tint: .red) {
                                Task { await deleteMarker(mk) }
                            }
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(ManiFlixTheme.cardFill(colorScheme))
                        )
                    }
                }
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)
        }
    }

    // MARK: - 5. Hệ thống

    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Trạng thái máy chủ")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                if let sys = systemInfo {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        statTile("Uptime", value: formatUptime(sys.uptimeSec ?? 0))
                        statTile("RAM (RSS)", value: String(format: "%.1f MB", sys.rssMb ?? 0))
                        statTile("Người dùng", value: "\(sys.usersCount ?? 0)")
                        statTile("Bình luận", value: "\(sys.commentsCount ?? 0)")
                        statTile("Báo cáo chờ", value: "\(sys.reportsCount ?? 0)")
                        statTile("Fund Banner", value: (sys.fundBannerEnabled ?? fundBannerEnabled) ? "Đang bật" : "Đã tắt")
                    }
                } else {
                    emptyRow("Đang tải thông số hệ thống...")
                }
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)

            VStack(alignment: .leading, spacing: 12) {
                Text("Điều khiển nhanh")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                Toggle("Hiển thị Banner Ủng hộ (Fund Banner)", isOn: Binding(
                    get: { fundBannerEnabled },
                    set: { next in
                        Task { await toggleFundBanner(enabled: next) }
                    }
                ))
                .tint(prefs.currentAccentColor)

                Button {
                    Task { await clearServerCache() }
                } label: {
                    Label("Xoá Cache API & Làm mới Bootstrap", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.red.opacity(0.88))
                        )
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
            }
            .padding(14)
            .adaptiveGlassCard(cornerRadius: 16)
        }
    }

    // MARK: - UI Helpers

    private func adminField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.subheadline)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(ManiFlixTheme.cardFill(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.6)
            )
    }

    private func tagBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(color.opacity(0.15))
            )
    }

    private func actionButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint)
                )
        }
        .buttonStyle(.plain)
    }

    private func statTile(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(ManiFlixTheme.cardFill(colorScheme))
        )
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
            .padding(.vertical, 6)
    }

    // MARK: - Actions

    private func reloadCurrentSection() async {
        guard let token = appState.token else {
            errorMessage = "Cần đăng nhập tài khoản quản trị."
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            switch selectedSection {
            case .announcements:
                let res = try await ManiFlixAPI.shared.fetchAdminAnnouncements(token: token)
                announcements = res.announcements ?? []
                if let fb = res.fundBannerEnabled { fundBannerEnabled = fb }
            case .users:
                let res = try await ManiFlixAPI.shared.fetchAdminUsers(token: token)
                users = res.users ?? []
            case .comments:
                let res = try await ManiFlixAPI.shared.fetchAdminComments(token: token)
                comments = res.comments ?? []
            case .markers:
                async let mTask = ManiFlixAPI.shared.fetchAdminMarkers(token: token)
                async let rTask = ManiFlixAPI.shared.fetchAdminReports(token: token)
                let (mRes, rRes) = try await (mTask, rTask)
                markers = mRes.markers ?? []
                reports = rRes.reports ?? []
            case .system:
                let res = try await ManiFlixAPI.shared.fetchAdminSystem(token: token)
                systemInfo = res
                if let fb = res.fundBannerEnabled { fundBannerEnabled = fb }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createAnnouncement() async {
        guard let token = appState.token else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await ManiFlixAPI.shared.createAdminAnnouncement(
                token: token,
                title: annTitle,
                message: annMessage,
                level: annLevel,
                linkUrl: annLinkUrl,
                linkLabel: annLinkLabel
            )
            annTitle = ""
            annMessage = ""
            annLinkUrl = ""
            annLinkLabel = ""
            statusMessage = "Đã phát thông báo mới."
            Haptics.notify(.success)
            await reloadCurrentSection()
            await appState.refreshActiveAnnouncement()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.notify(.error)
        }
    }

    private func toggleAnnouncement(id: String, active: Bool) async {
        guard let token = appState.token else { return }
        do {
            _ = try await ManiFlixAPI.shared.toggleAdminAnnouncement(token: token, id: id, active: active)
            statusMessage = active ? "Đã bật thông báo." : "Đã tắt thông báo."
            Haptics.impact(.light)
            await reloadCurrentSection()
            await appState.refreshActiveAnnouncement()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteAnnouncement(id: String) async {
        guard let token = appState.token else { return }
        do {
            _ = try await ManiFlixAPI.shared.deleteAdminAnnouncement(token: token, id: id)
            statusMessage = "Đã xoá thông báo."
            Haptics.impact(.light)
            await reloadCurrentSection()
            await appState.refreshActiveAnnouncement()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateUserRole(username: String, isAdmin: Bool) async {
        guard let token = appState.token else { return }
        do {
            _ = try await ManiFlixAPI.shared.setAdminUserRole(token: token, username: username, isAdmin: isAdmin)
            statusMessage = "Đã cập nhật quyền cho @\(username)."
            Haptics.notify(.success)
            await reloadCurrentSection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateUserStatus(username: String, commentBanned: Bool?, banned: Bool?) async {
        guard let token = appState.token else { return }
        do {
            _ = try await ManiFlixAPI.shared.setAdminUserStatus(
                token: token,
                username: username,
                commentBanned: commentBanned,
                banned: banned
            )
            statusMessage = "Đã cập nhật trạng thái @\(username)."
            Haptics.notify(.success)
            await reloadCurrentSection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteComment(slug: String, id: String) async {
        guard let token = appState.token else { return }
        do {
            _ = try await ManiFlixAPI.shared.deleteAdminComment(token: token, slug: slug, id: id)
            comments.removeAll { $0.id == id && $0.slug == slug }
            statusMessage = "Đã xoá bình luận."
            Haptics.impact(.light)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveMarker() async {
        guard let token = appState.token else { return }
        let startVal = Double(newMarkerStart.replacingOccurrences(of: ",", with: ".")) ?? 0
        let endVal = Double(newMarkerEnd.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard endVal > startVal else {
            errorMessage = "Thời điểm kết thúc phải lớn hơn bắt đầu."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await ManiFlixAPI.shared.saveAdminMarker(
                token: token,
                slug: newMarkerSlug,
                ep: newMarkerEp.isEmpty ? "1" : newMarkerEp,
                type: newMarkerType,
                mode: newMarkerMode,
                start: startVal,
                end: endVal,
                label: newMarkerLabel
            )
            newMarkerStart = ""
            newMarkerEnd = ""
            newMarkerLabel = ""
            statusMessage = "Đã lưu mốc cắt mới."
            Haptics.notify(.success)
            await reloadCurrentSection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteMarker(_ mk: AdminMarkerRecord) async {
        guard let token = appState.token else { return }
        do {
            _ = try await ManiFlixAPI.shared.deleteAdminMarker(
                token: token,
                slug: mk.slug,
                ep: mk.ep,
                id: mk.markerId ?? ""
            )
            markers.removeAll { $0.id == mk.id }
            statusMessage = "Đã xoá mốc \(mk.slug)."
            Haptics.impact(.light)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleReport(id: String, action: String) async {
        guard let token = appState.token else { return }
        do {
            _ = try await ManiFlixAPI.shared.handleAdminReport(token: token, id: id, action: action)
            reports.removeAll { $0.id == id }
            statusMessage = action == "approve" ? "Đã duyệt báo cáo." : "Đã từ chối báo cáo."
            Haptics.notify(.success)
            if action == "approve" {
                await reloadCurrentSection()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runIntroScan() async {
        guard let token = appState.token else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let res = try await ManiFlixAPI.shared.scanAdminIntroSkipper(
                token: token,
                slug: scanSlug,
                title: scanTitle,
                ep: scanEp
            )
            statusMessage = "Đã quét \(res.scannedCount ?? 0) mục, tìm thấy \(res.foundCount ?? 0) mốc."
            Haptics.notify(.success)
            await reloadCurrentSection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearServerCache() async {
        guard let token = appState.token else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await ManiFlixAPI.shared.clearAdminCache(token: token)
            statusMessage = "Đã xoá cache máy chủ và làm mới dữ liệu."
            Haptics.notify(.success)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleFundBanner(enabled: Bool) async {
        guard let token = appState.token else { return }
        fundBannerEnabled = enabled
        do {
            let res = try await ManiFlixAPI.shared.setAdminFundBanner(token: token, enabled: enabled)
            fundBannerEnabled = res.fundBannerEnabled ?? enabled
            statusMessage = fundBannerEnabled ? "Đã bật Fund Banner." : "Đã tắt Fund Banner."
            Haptics.impact(.light)
        } catch {
            fundBannerEnabled = !enabled
            errorMessage = error.localizedDescription
        }
    }

    private func formatUptime(_ sec: Int) -> String {
        let days = sec / 86400
        let hours = (sec % 86400) / 3600
        let mins = (sec % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "dd/MM HH:mm"
        return df
    }()

    private func formatTimestamp(_ millis: Double) -> String {
        Self.dateFormatter.string(from: Date(timeIntervalSince1970: millis / 1000.0))
    }
}
