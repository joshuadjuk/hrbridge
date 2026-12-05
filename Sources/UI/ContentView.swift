import SwiftUI
import UIKit

struct ContentView: View {
    @ObservedObject private var ble = HRBridgeManager.shared
    @ObservedObject private var heartbeat = HeartbeatUploader.shared
    @State private var share: ShareItem?
    @State private var confirmForget = false

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Status")) {
                    HStack {
                        Circle().fill(statusColor).frame(width: 10, height: 10)
                        Text(ble.state.label)
                        Spacer()
                        Text(ble.deviceName ?? "-").foregroundColor(.secondary)
                    }
                    if let battery = ble.battery {
                        LabeledRow(title: "Baterai jam", value: "\(battery)%")
                    }
                }

                Section(header: Text("Detak jantung")) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(ble.lastBPM.map(String.init) ?? "--")
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("bpm").font(.title3).foregroundColor(.secondary)
                        Spacer()
                        Image(systemName: "heart.fill")
                            .foregroundColor(ble.lastBPM == nil ? .gray : .red)
                            .font(.title)
                    }
                    if let t = ble.lastSampleTime {
                        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                            LabeledRow(title: "Diterima",
                                       value: "\(TimeFormat.clock(t)) (\(max(0, Int(ctx.date.timeIntervalSince(t)))) dtk lalu)")
                        }
                    }
                    LabeledRow(title: "Sensor contact", value: contactText)
                }

                Section(header: Text("Data")) {
                    LabeledRow(title: "Sampel hari ini", value: "\(ble.todayCount)")
                    Button("Bagikan data hari ini") {
                        let url = SampleStore.shared.todayFileURL()
                        if FileManager.default.fileExists(atPath: url.path) {
                            share = ShareItem(urls: [url])
                        }
                    }
                }

                Section(header: Text("Dead man's switch")) {
                    LabeledRow(title: "Heartbeat",
                               value: heartbeat.enabled && !heartbeat.urlString.isEmpty ? "aktif" : "nonaktif")
                    if let t = heartbeat.lastSentAt {
                        LabeledRow(title: "Terakhir dikirim", value: TimeFormat.clock(t))
                    }
                    if let r = heartbeat.lastResult {
                        Text(r).font(.footnote).foregroundColor(.secondary)
                    }
                    NavigationLink(destination: HeartbeatSettingsView()) { Text("Pengaturan heartbeat") }
                }

                Section(header: Text("Aksi")) {
                    Button("Hubungkan ulang") { ble.reconnect() }
                    Button("Lupakan perangkat", role: .destructive) { confirmForget = true }
                }

                Section(header: Text("Log")) {
                    NavigationLink(destination: LogView()) { Text("Lihat log") }
                }

                Section {
                    Text("Jangan tutup paksa app dari app switcher, karena logging akan berhenti.")
                        .font(.footnote)
                        .foregroundColor(.orange)
                    Text("File data ada di app Files → On My iPhone → HRBridge → data.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("HRBridge")
            .confirmationDialog("Hapus perangkat tersimpan dan cari ulang?",
                                isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Lupakan perangkat", role: .destructive) { ble.forgetDevice() }
            }
            .sheet(item: $share) { item in
                ShareSheet(items: item.urls)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var statusColor: Color {
        switch ble.state {
        case .connected: return .green
        case .connecting, .searching, .idle: return .yellow
        case .disconnected: return .orange
        case .bluetoothOff, .unauthorized, .unsupported: return .red
        }
    }

    private var contactText: String {
        guard ble.lastBPM != nil else { return "-" }
        guard ble.contactSupported else { return "tidak didukung" }
        return (ble.lastContact ?? false) ? "terdeteksi" : "tidak kontak"
    }
}

struct LabeledRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary).monospacedDigit()
        }
    }
}

struct LogView: View {
    @ObservedObject private var log = AppLog.shared
    @State private var share: ShareItem?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(log.lines.enumerated()), id: \.offset) { item in
                        Text(item.element)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .id(item.offset)
                    }
                }
                .padding(8)
            }
            .onAppear { scrollToEnd(proxy) }
            .onChange(of: log.lines.count) { _ in scrollToEnd(proxy) }
        }
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    let files = AppLog.shared.listFiles()
                    if !files.isEmpty { share = ShareItem(urls: Array(files.suffix(3))) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .sheet(item: $share) { item in
            ShareSheet(items: item.urls)
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        guard !log.lines.isEmpty else { return }
        proxy.scrollTo(log.lines.count - 1, anchor: .bottom)
    }
}

struct HeartbeatSettingsView: View {
    @ObservedObject private var heartbeat = HeartbeatUploader.shared
    @State private var url = HeartbeatUploader.shared.urlString
    @State private var enabled = HeartbeatUploader.shared.enabled

    private var valid: Bool { HeartbeatUploader.buildURL(template: url, n: 0, m: 0) != nil }

    var body: some View {
        Form {
            Section(header: Text("URL webhook"),
                    footer: Text("Tempel URL webhook heartbeat dari Shortcut \"xwatch\", termasuk tokennya. "
                                 + "Tulis {n} dan {m} di tempat nilai jumlah sampel dan umur sampel (menit); "
                                 + "kalau tidak ada, app menambahkan ?n=…&m=… sendiri. Harus https.")) {
                TextField("https://…", text: $url)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .font(.system(.footnote, design: .monospaced))
                if !url.isEmpty && !valid {
                    Text("URL tidak valid").foregroundColor(.red).font(.footnote)
                }
            }
            Section(footer: Text("Heartbeat dikirim setiap ada data detak jantung baru dari jam "
                                 + "(paling sering tiap 4 menit), juga saat app di background.")) {
                Toggle("Kirim heartbeat", isOn: $enabled)
                Button("Simpan") { heartbeat.configure(url: url, enabled: enabled) }
                    .disabled(enabled && !valid)
            }
            Section {
                Button("Kirim heartbeat tes") {
                    heartbeat.configure(url: url, enabled: enabled)
                    heartbeat.sendTest()
                }
                .disabled(!valid)
                if let r = heartbeat.lastResult {
                    Text(r).font(.footnote).foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("Heartbeat DMS")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
