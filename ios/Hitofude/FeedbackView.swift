import SwiftUI

struct FeedbackView: View {
    let context: String
    @Environment(\.dismiss) private var dismiss
    @State private var category = "不具合"
    @State private var note = ""
    @State private var state = SendState.editing
    private enum SendState: Equatable { case editing, sending, sent, failed }
    private let categories = ["不具合", "操作しづらい", "難しすぎる", "よかった", "その他"]

    private var report: String { FeedbackSubmission.report(category: category, note: note, context: context) }
    private var canSend: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && state != .sending && state != .sent }

    var body: some View {
        NavigationStack {
            Form {
                Section("気づいたこと") {
                    Picker("種類", selection: $category) {
                        ForEach(categories, id: \.self) { Text($0) }
                    }
                    TextEditor(text: $note).frame(minHeight: 120)
                        .accessibilityLabel("感想や、問題が起きたときの操作")
                        .onChange(of: note) { _, text in
                            if text.count > 1000 { note = String(text.prefix(1000)) }
                            if state == .failed { state = .editing }
                        }
                    Text("操作手順や、どうなってほしかったかを教えてください。個人情報は書かないでください。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("一緒に添える情報") { Text(context).font(.footnote).textSelection(.enabled) }
                Section {
                    switch state {
                    case .sent:
                        Label("送りました。ありがとうございます！", systemImage: "checkmark.circle")
                        Button("閉じる") { dismiss() }
                    case .sending:
                        HStack { ProgressView(); Text("送っています…") }
                    case .editing, .failed:
                        Button { Task { await send() } } label: {
                            Label("送る", systemImage: "paperplane")
                        }.disabled(!canSend)
                        if state == .failed {
                            Text("送れませんでした。通信を確かめて、もう一度押してください。").foregroundStyle(.red)
                            ShareLink(item: report) { Label("報告文をコピー", systemImage: "doc.on.doc") }
                            Link("フォームで送る", destination: HitofudeLinks.feedbackForm)
                        }
                    }
                } footer: {
                    Text("「送る」を押したときだけ、書いた内容と上の情報を運営者のGoogleフォームへ送ります。返事がほしいときは、サポートページのフォームに連絡先を書いて送ってください。")
                }
            }
            .navigationTitle("不具合・感想を送る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } } }
        }
    }

    private func send() async {
        guard canSend else { return }
        state = .sending
        let sent = await FeedbackSubmission.send(category: category, report: report)
        state = sent ? .sent : .failed
    }
}

/// Sends a report straight to the game's Google Form. Only runs when the player presses 「送る」.
enum FeedbackSubmission {
    static let endpoint = URL(string: "https://docs.google.com/forms/d/e/1FAIpQLSfTL588xw2OuYpiyKbB4_TfbRErp8OAjiPblSyufe8CBvb3hA/formResponse")!
    static let kindField = "entry.2030270071"
    static let bodyField = "entry.1118396314"

    static func report(category: String, note: String, context: String) -> String {
        "【\(category)】\n\(note.trimmingCharacters(in: .whitespacesAndNewlines))\n\n\(context)"
    }

    /// The form offers 不具合／感想・要望／その他.
    static func formKind(_ category: String) -> String {
        switch category {
        case "不具合": "不具合"
        case "その他": "その他"
        default: "感想・要望"
        }
    }

    static func request(category: String, report: String) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let fields = [(kindField, formKind(category)), (bodyField, report)]
        request.httpBody = Data(fields.map { "\($0)=\(encode($1))" }.joined(separator: "&").utf8)
        return request
    }

    static func encode(_ value: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    static func send(category: String, report: String) async -> Bool {
        do {
            let (_, response) = try await URLSession.shared.data(for: request(category: category, report: report))
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }
}

struct AnalyticsSettingsView: View {
    @ObservedObject var analytics: PlayAnalytics
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("プレイ状況の計測に協力する", isOn: Binding(get: { analytics.enabled }, set: { analytics.setEnabled($0) }))
                        .disabled(!analytics.available)
                    if !analytics.available { Text("このバージョンでは計測は利用できません。プレイには影響しません。").font(.footnote) }
                } footer: {
                    Text("初期設定はオフです。オンにすると、問題開始・ヒント・クリア・中断・復帰、難易度、進捗、プレイ時間をGoogleのFirebase Analyticsに送信し、遊びやすさの改善に使います。オフでもすべての問題を遊べます。")
                }
                Section("送る情報について") {
                    Text("アプリのインストールや一回の挑戦を区別する識別子、端末・OS・アプリの情報や、おおよその地域も扱います。完全に匿名のデータではありません。氏名、メールアドレス、入力した感想、問題の答えやなぞった経路は計測に送りません。広告目的では利用しません。")
                    Text("オフにすると以降の計測を止め、端末内の計測データと計測用のアプリ識別子をリセットします。ゲームの記録は消えません。すでに送信したデータをGoogle側から削除する操作ではありません。")
                    Link("プライバシーポリシー", destination: HitofudeLinks.privacy)
                }
            }
            .navigationTitle("プレイ状況の計測")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
        }
    }
}

